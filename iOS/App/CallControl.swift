import AppIntents
import Foundation
import Security
import WidgetKit
#if os(iOS)
import ActivityKit
#endif

// Ported from upstream PallavAg/mobile-dive main (761c0b7) iOS/App/CallControl.swift,
// renamed Mobile Dive -> SkyDive. NOT wired up in the free-sideload build:
// the DiveControls extension is source-only (see iOS/Controls/README.md),
// project.yml does not embed it, the main app has no DiveControlGroup
// Info.plist value or keychain-access-groups entitlement, and FlightLive
// never creates CallControlSync/ControlActivity. Every entry point below
// therefore degrades to idle/no-op. Unverified on device in this fork.

/// Second batch (bring the previous app back to the front): the Rust FFI
/// `flight_bring_back` now exists in Native/Names.rs and is declared in
/// Native/Context.h (prepare.sh copies that header into App/), so the next
/// libroamrun_device.a built from source will contain the symbol. There is
/// deliberately no Swift caller yet, and this gate defaults off. Wiring it
/// needs changes outside this file: FlightDriver.bringBack(_:) on its
/// labels queue, plus FlightLive tracking the outside pid and using it as
/// the goBack() fallback when lastApp is nil (upstream does exactly that).
enum BringBack {
    static let key = "flight.bringBack"
    static let defaultValue = false

    static func enabled(in store: UserDefaults = .standard) -> Bool {
        store.object(forKey: key) as? Bool ?? defaultValue
    }
}

enum CallDestination: String, AppEnum {
    case start, stop, refresh
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "SkyDive call" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.start: "Start a Call", .stop: "Stop Call", .refresh: "Refresh Call Status"]
    }
}

#if !DIVE_CONTROL_EXTENSION
/// The intent can run before Settings opens. Both use the same default.
/// Upstream defaults this on; this fork has no Settings toggle for it yet
/// and no embedded route extension to switch to, so it defaults off.
enum ControlVPN {
    static let key = "flight.controlSwitchVPN"
    static let defaultValue = false

    static func maySwitch(in store: UserDefaults = .standard) -> Bool {
        store.object(forKey: key) as? Bool ?? defaultValue
    }
}
#endif

/// The widget supplies the button. Only the main app hosts the call, even
/// when iOS wakes it without bringing a window to the front.
struct DiveControlIntent: AppIntent {
    static let title: LocalizedStringResource = "SkyDive"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static var supportedModes: IntentModes { .background }
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    static var isDiscoverable: Bool { false }
    @Parameter(title: "Call") var target: CallDestination

    init() {}
    init(_ target: CallDestination) { self.target = target }

    @MainActor func perform() async throws -> some IntentResult {
        #if DIVE_CONTROLS_ENABLED && !DIVE_CONTROL_EXTENSION
        // Enabling the control requires a ControlHost in FlightLive that
        // owns setup/live across entry points and can start in the
        // background; neither exists in the free-sideload build, whose
        // FlightLive.start() requires the app to be active. See
        // iOS/Controls/README.md before defining DIVE_CONTROLS_ENABLED.
        try await ControlHost.press(target)
        #endif
        return .result()
    }
}

#if os(iOS)
// This control starts the shared microphone and spoken replies together.
extension DiveControlIntent: AudioRecordingIntent, AudioPlaybackIntent, LiveActivityIntent {}

/// Nothing from the shared display or spoken conversation belongs on the
/// Lock Screen. The system can show only connection state and elapsed time.
struct DiveCallAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var connectedAt: Date?
    }
}

#if !DIVE_CONTROL_EXTENSION
@MainActor final class ControlActivity {
    private typealias Call = Activity<DiveCallAttributes>
    private var current: Call?
    private var observation: Task<Void, Never>?

    init() {
        // A killed process cannot finish its own Live Activity.
        for old in Call.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func begin(onDismiss: @escaping @MainActor () -> Void) throws {
        let content = ActivityContent<DiveCallAttributes.ContentState>(
            state: .init(connectedAt: nil), staleDate: Date().addingTimeInterval(90))
        let activity = try Call.request(attributes: DiveCallAttributes(), content: content, pushType: nil)
        current = activity
        observation = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled, self?.current?.id == activity.id else { return }
                if state == .dismissed || state == .ended {
                    onDismiss()
                    return
                }
            }
        }
    }

    func connected() {
        guard let current else { return }
        let now = Date()
        Task {
            await current.update(.init(state: .init(connectedAt: now), staleDate: nil))
        }
    }

    func end() async {
        observation?.cancel()
        observation = nil
        let closing = current
        current = nil
        await closing?.end(nil, dismissalPolicy: .immediate)
    }
}
#endif
#endif

/// The control's Keychain group holds the phase, its time and a one-byte
/// marker while waiting for the extension to read the end of a call.
/// It cannot read the app's credentials.
enum CallControl: String, Codable, Sendable {
    case idle, starting, live, stopping
    static let kind = "SkyDive.Call"

    var action: CallDestination {
        switch self {
        case .idle: return .start
        case .starting, .live: return .stop
        case .stopping: return .refresh
        }
    }

    struct Snapshot: Codable {
        let phase: CallControl
        let time: Date

        // Limit stale state if the process dies without finishing. Startup
        // has a 170 s watchdog and a live call renews once a minute.
        func value(at now: Date) -> CallControl {
            let lifetime: TimeInterval
            switch phase {
            case .idle: return .idle
            case .starting: lifetime = 180
            case .live: lifetime = 90
            case .stopping: lifetime = 15
            }
            return (0..<lifetime).contains(now.timeIntervalSince(time)) ? phase : .idle
        }
    }

    private static func key(_ account: String = "phase") -> [String: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DiveControlGroup") as? String,
              !group.isEmpty else { return nil }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccessGroup as String: group,
                kSecAttrService as String: kind, kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: false]
    }

    static func read() -> Self {
        guard var query = key() else { return .idle }
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        let result = SecItemCopyMatching(query as CFDictionary, &value)
        // Acknowledge a real idle read, never a locked Keychain or an
        // expired snapshot. The extension cannot overwrite a newer phase.
        #if DIVE_CONTROL_EXTENSION
        if result == errSecItemNotFound, let pending = key("awaiting-idle") {
            SecItemDelete(pending as CFDictionary)
        }
        #endif
        guard result == errSecSuccess,
              let data = value as? Data, let status = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return .idle }
        return status.value(at: Date())
    }

    #if !DIVE_CONTROL_EXTENSION
    // The marker holds one constant byte. Only the provider clears it
    // after reading idle. No activity history is kept.
    static func requestIdleRead() -> Bool {
        guard var query = key("awaiting-idle") else { return false }
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecValueData as String] = Data([1])
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecDuplicateItem
    }

    static func idleWasRead() -> Bool {
        guard let query = key("awaiting-idle") else { return false }
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound
    }

    func save() -> Bool {
        guard let query = Self.key() else { return false }
        if self == .idle {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(Snapshot(phase: self, time: Date())) else { return false }
        let fields: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }
    #endif
}

#if !DIVE_CONTROL_EXTENSION
/// A single writer handles calls from every entry point. Setup and local
/// connection checks never turn the button into a call cancellation action.
@MainActor final class CallControlSync {
    private(set) var state: CallControl = .idle
    private(set) var pending: Task<Void, Never>?
    private(set) var awaitingIdle = false
    private let save: (CallControl) -> Bool
    private let reload: () -> Void
    private let requestIdleRead: () -> Bool
    private let idleWasRead: () -> Bool
    private let retry: () -> Void
    private let delays: [Duration]

    init(save: @escaping (CallControl) -> Bool = { $0.save() },
         reload: @escaping () -> Void = { ControlCenter.shared.reloadControls(ofKind: CallControl.kind) },
         requestIdleRead: @escaping () -> Bool = CallControl.requestIdleRead,
         idleWasRead: @escaping () -> Bool = CallControl.idleWasRead,
         retry: @escaping () -> Void = { ControlCenter.shared.reloadAllControls() },
         delays: [Duration] = [.milliseconds(500), .seconds(1), .seconds(2)]) {
        self.save = save
        self.reload = reload
        self.requestIdleRead = requestIdleRead
        self.idleWasRead = idleWasRead
        self.retry = retry
        self.delays = delays
    }

    func update(_ phase: SoloPhase, checking: Bool) {
        let next: CallControl
        switch checking ? .idle : phase {
        case .idle, .testing: next = .idle
        case .waking, .sharing, .connecting: next = .starting
        case .live: next = .live
        case .stopping: next = .stopping
        }
        guard next != state else { return }
        pending?.cancel()
        pending = nil
        awaitingIdle = false
        state = next
        publish(confirmIdle: next == .idle)
    }

    func publish(confirmIdle: Bool = false, renewal: Bool = false) {
        let saved = save(state)
        if confirmIdle { awaitingIdle = requestIdleRead() }
        if !renewal { reload() }
        // A reload request can be coalesced with the preceding stop.
        // Retry only until the extension reads idle or the phase changes.
        guard pending == nil, confirmIdle || !saved else { return }
        pending = Task { [weak self, delays] in
            var written = saved
            defer { if !Task.isCancelled { self?.pending = nil } }
            for delay in delays {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                if written && confirmIdle && self.awaitingIdle && self.idleWasRead() { return }
                if !written { written = self.save(self.state) }
                self.retry()
                if written && !confirmIdle { return }
            }
            if confirmIdle, let first = delays.first { try? await Task.sleep(for: first) }
        }
    }
}
#endif
