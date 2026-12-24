import SwiftUI
import UIKit

/// Each screen follows a real setup milestone. Only the owner can approve
/// pairing, the local VPN, installation or account access.
struct FlightGuide: View {
    @ObservedObject var model: FlightLive
    @ObservedObject var device: FlightModel
    let finish: () -> Void
    let test: () -> Void
    /// Opens the page about OpenRouter, the other account that works.
    let router: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scene
    @State private var showingDetails = false
    @State private var recheck = false
    @AppStorage(AppLanguage.key) private var uiLanguage = AppLanguage.system.rawValue
    private var busy: Bool { device.pairing || device.busy || model.phase != .idle || model.signingIn }
    private var repair: Bool { model.needsPairing || device.repairSuggested }
    /// The latest failure from pairing, the tap test or the connection check.
    private var fault: FlightFault? { busy ? nil : device.fault ?? model.fault }
    private var report: String { device.fault != nil ? device.report : model.report }
    private var error: Bool { fault != nil }
    private var offer: Bool { model.supportStep == .offer && !busy && !error }
    private var verified: Bool { !repair && model.readyForLogin && !busy && !error }
    private var complete: Bool { verified && model.signedIn }
    private var step: Int { !device.paired || device.pairing || repair ? 1 : (verified ? 3 : 2) }
    private var title: String {
        if device.pairing || device.busy { return device.title }
        if let fault { return fault.title }
        if repair && !busy { return L.t("Pair this iPhone again", "重新配对这台 iPhone") }
        if model.signingIn { return L.t("Finish signing in", "完成登录") }
        if let t = model.supportStep.title { return t }
        if model.phase == .stopping { return model.status.isEmpty ? L.t("Finishing up", "收尾中") : L.t("Checking controls", "正在检查控制") }
        if model.phase != .idle { return L.t("Checking controls", "正在检查控制") }
        if !device.paired { return device.title.isEmpty ? L.t("Your iPhone, by voice", "用语音控制你的 iPhone") : device.title }
        if verified { return L.t("Controls verified", "控制已验证") }
        return L.t("Check this iPhone", "检查这台 iPhone")
    }
    private var subtitle: String {
        if device.pairing || device.busy { return device.info }
        if let fault { return fault.message }
        if repair && !busy {
            return
                L.t("iOS didn’t accept the saved pairing. Pair again on Wi-Fi. Your ChatGPT sign-in stays in place.", "iOS 未接受已保存的配对。请在 Wi-Fi 下重新配对，ChatGPT 登录不受影响。")
        }
        if model.signingIn { return L.t("Return here after approving in Safari.", "在 Safari 批准后回到这里。") }
        if offer { return L.t("One small download lets Skydive tap, type and switch apps.", "一次小下载，让 SkyDive 能点按、输入和切换应用。") }
        if busy { return model.status.isEmpty ? L.t("Keep SkyDive open.", "请保持 SkyDive 打开。") : model.status }
        if !device.paired {
            return device.info.isEmpty
                ? L.t("Ask Skydive to open apps, tap and type. Pair this iPhone on Wi-Fi to get started.", "让 SkyDive 打开应用、点按和输入。在 Wi-Fi 下配对这台 iPhone 开始使用。")
                : device.info
        }
        if complete {
            return L.t("Try a tap here, or finish setup and start talking to Skydive.", "在这里试一次点按，或完成设置开始和 SkyDive 对话。")
        }
        if verified {
            return model.brain.routed ? L.t("Connect your API to use your own key.", "连接你的 API，使用自己的密钥。") : L.t("Connect ChatGPT to use Skydive.", "连接 ChatGPT 使用 SkyDive。")
        }
        return L.t("You’re paired. Let’s make sure Skydive can control your iPhone.", "已配对。确认 SkyDive 能控制你的 iPhone。")
    }
    private var note: String {
        if busy { return "" }
        if fault != nil { return "" }
        if repair { return "Approve SkyDive in Settings → Privacy & Security → Developer Mode." }
        let files = "Setup may download 20.5\u{00A0}MB and send device details to Apple."
        if !device.paired { return "Pairing stays on your iPhone. " + files }
        if offer { return "20.5 MB from GitHub or jsDelivr. Apple receives device details to approve setup." }
        if verified && !model.signedIn {
            return "Independent app. Sign-in may say Codex."
        }
        if complete { return "You’ll approve the mic and screen before each call." }
        return "Uses a local VPN, which may disconnect yours. " + files
    }
    var body: some View {
        GeometryReader { bounds in
            let tight = bounds.size.height < 660 || type.isAccessibilitySize
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        FlightCloud(
                            symbol: error ? "exclamationmark" : verified ? "checkmark" : nil,
                            moving: busy, paused: showingDetails || scene != .active
                        )
                        .frame(height: error ? (tight ? 72 : 104) : tight ? 116 : (device.pairing ? 148 : min(190, bounds.size.height * 0.29)))
                        .padding(.bottom, error ? 16 : tight ? 22 : 38)
                        if !model.supportStep.busy {
                            SetupSteps(step: step, finished: complete)
                        }
                        Text(title).font(.system(size: 30, weight: .bold))
                            .tracking(-0.9).multilineTextAlignment(.center)
                            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader).padding(.top, 20)
                            .padding(.horizontal, 18)
                        if let progress = model.supportStep.progress {
                            let value = model.checked ? 1 : progress
                            ProgressView(value: value)
                                .progressViewStyle(SetupTrack())
                                .accessibilityLabel("Setup progress")
                                .accessibilityIdentifier("flight.preparation.progress")
                                .frame(maxWidth: 230).padding(.horizontal, 28).padding(.top, 24)
                                .animation(reduced ? nil : .easeOut(duration: 0.23), value: value)
                        } else {
                            Text(subtitle).font(.body).foregroundStyle(FlightPalette.detail)
                                .lineSpacing(3).frame(maxWidth: 320).fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 24).padding(.top, 12)
                            if let fault {
                                FaultSteps(fault: fault).padding(.horizontal, 22).padding(.top, 20)
                            }
                            if device.pairing {
                                Text(
                                    "If iOS needs a restart, confirm Developer Mode after unlocking, then pair again."
                                )
                                .foregroundStyle(FlightPalette.detail).font(.subheadline).padding(.horizontal, 32)
                                .padding(.top, 18)
                            } else if busy {
                                ProgressView().tint(FlightPalette.action).padding(.top, 20)
                            }
                        }
                        if type.isAccessibilitySize { footer.padding(.top, 16) }
                    }
                    .padding(.vertical, 12).frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
                .id(step.description + title)
                VStack(spacing: 12) {
                    Group { if let fault {
                        HStack(spacing: 28) {
                            FaultDetailsButton(fault: fault, report: report)
                            if fault.fix == .appSettings {
                                Button(L.t("Try again", "重试")) { device.paired ? check() : device.pair() }
                                    .accessibilityIdentifier("flight.recheck")
                            } else if device.paired && fault.fix != .retry && fault.fix != .prepare {
                                Button(L.t("Check again", "重新检查"), action: check)
                                    .accessibilityIdentifier("flight.recheck")
                            }
                        }
                    } else if repair && !busy {
                        Button(L.t("Check again", "重新检查"), action: check)
                            .accessibilityIdentifier("flight.recheck")
                    } else if complete {
                        Button(L.t("Test one tap", "测试点按"), action: test).accessibilityIdentifier("flight.guide.tap")
                    } else if offer {
                        Button(L.t("Setup details", "设置详情")) { showingDetails = true }
                            .accessibilityIdentifier("flight.details")
                    } }.buttonStyle(FlightTextButton())
                    mainButton
                    if !type.isAccessibilitySize { footer }
                }
                .frame(maxWidth: 380).padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 16)
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.36), value: step)
            .animation(reduced ? nil : .easeInOut(duration: 0.25), value: offer)
        }
        .multilineTextAlignment(.center)
        .sheet(
            isPresented: $showingDetails,
            onDismiss: {
                defer { recheck = false }
                if recheck && offer && scene == .active { model.checkConnection() }
            }
        ) {
            FlightPage(title: L.key("Setup details", "设置详情"), id: "flight.details.done", close: { showingDetails = false }) {
                FlightSection {
                    info("What it is", "iphone", .sky,
                        "Apple’s Developer Disk Image adds the controls Skydive needs. Use it only if you’re authorized to use Apple’s developer tools.")
                    info("Where it comes from", "arrow.down", .mint,
                        "SkyDive downloads 20.5 MB over Wi-Fi from doronz88’s DeveloperDiskImage mirror on GitHub, or its copy on jsDelivr, and checks every file against Xcode 27C47. It downloads before starting the local VPN, so your own VPN stays on until then.")
                    info("What Apple receives", "lock.shield.fill", .lilac,
                        "For signing, SkyDive sends device identifiers directly to Apple. Your screen and microphone stay private during setup.")
                }
                Button(L.t("Check again", "重新检查")) {
                    recheck = true
                    showingDetails = false
                }
                .buttonStyle(FlightButton(.quiet)).accessibilityIdentifier("flight.recheck")
            }
            .presentationDetents(type.isAccessibilitySize ? [.large] : [.fraction(0.62), .large])
        }
    }

    @ViewBuilder private var footer: some View {
        if !note.isEmpty {
            Text(note).font(.footnote).foregroundStyle(FlightPalette.detail)
                .lineSpacing(2).padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func info(_ title: LocalizedStringKey, _ icon: String, _ hue: FlightHue, _ copy: LocalizedStringKey) -> some View {
        FlightRow(title: title, note: copy, icon: icon, hue: hue).padding(.vertical, 3)
    }
    @ViewBuilder private var mainButton: some View {
        if busy {
            if model.supportStep == .installing || model.phase == .stopping {
                Color.clear.frame(height: 60).accessibilityHidden(true)
            } else {
                button("Cancel", "stop", secondary: true) {
                    if device.pairing || device.busy {
                        device.stop()
                    } else if model.signingIn {
                        model.cancelSignIn()
                    } else {
                        model.stop()
                    }
                }
            }
        } else if let fault, fault.fix != .none {
            switch fault.fix {
            case .pair: button("Pair again", "repair", action: device.pair)
            case .appSettings: button("Open Settings", "settings.open", action: AppSettings.open)
            case .signIn: accounts
            case .prepare where model.supportStep == .offer:
                button("Try again", "prepare", action: model.prepareControls)
            default:
                if device.paired { button("Try again", "verify", action: check) }
                else { button("Pair this iPhone", "pair", action: device.pair) }
            }
        } else if repair {
            button("Pair again", "repair", action: device.pair)
        } else if !device.paired {
            button("Pair this iPhone", "pair", action: device.pair)
        } else if offer {
            button("Download and install", "prepare", action: model.prepareControls)
        } else if !verified {
            button("Check connection", "verify", action: check)
        } else if !model.signedIn {
            accounts
        } else {
            button("Finish setup", "finish", action: finish)
        }
    }
    /// Either account is enough.
    @ViewBuilder private var accounts: some View {
        if model.brain.routed {
            button("Connect your API", "connect", action: router)
            other("Use ChatGPT instead") { model.signIn(.skydive) }
        } else {
            button("Connect ChatGPT", "connect") { model.signIn() }
            other("Use your own API instead", action: router)
        }
    }
    private func other(_ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(label, action: action).font(.subheadline.weight(.medium)).foregroundStyle(FlightPalette.action)
            .buttonStyle(.plain).frame(minHeight: 44).contentShape(Rectangle())
            .accessibilityIdentifier("flight.connect.other")
    }
    private func check() {
        device.repairSuggested = false
        device.dismissFault()
        model.checkConnection()
    }
    private func button(_ label: String, _ id: String, secondary: Bool = false, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(label).font(.headline)
                if !secondary { Image(systemName: "arrow.right").font(.callout.bold()).accessibilityHidden(true) }
            }
        }.buttonStyle(FlightButton(secondary ? .quiet : .primary))
            .accessibilityIdentifier("flight." + id)
    }
}

/// The whole of setup at a glance, so nobody wonders how much is left.
private struct SetupSteps: View {
    let step: Int
    let finished: Bool
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(["Pair", "Check", "Connect"].enumerated()), id: \.element) { index, name in
                let done = finished || index + 1 < step, now = !finished && index + 1 == step
                if index > 0 {
                    Capsule().fill(FlightPalette.ink.opacity(done || now ? 0.35 : 0.12)).frame(width: 16, height: 2)
                }
                HStack(spacing: 6) {
                    ZStack {
                        Circle().fill(now ? FlightPalette.ink : done ? FlightPalette.sea : FlightPalette.ink.opacity(0.09))
                        if done { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white) }
                        else { Text("\(index + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(now ? .white : FlightPalette.detail) }
                    }
                    .frame(width: 22, height: 22)
                    if !type.isAccessibilitySize {
                        Text(name).font(.footnote.weight(.semibold)).foregroundStyle(now ? FlightPalette.ink : FlightPalette.detail)
                            .fixedSize()
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore).accessibilityLabel(finished ? "Setup complete" : "Step \(step) of 3")
    }
}

/// Keep a single native progress element. The track itself is decoration.
private struct SetupTrack: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        let fraction = configuration.fractionCompleted ?? 0
        Capsule().fill(FlightPalette.ink.opacity(0.09))
            .overlay(alignment: .leading) {
                GeometryReader { track in
                    Capsule().fill(
                        LinearGradient(
                            colors: [FlightPalette.action, Color(red: 0.09, green: 0.71, blue: 0.82)],
                            startPoint: .leading, endPoint: .trailing)
                    )
                    .frame(width: track.size.width * fraction)
                }
            }
            .frame(height: 7)
    }
}
