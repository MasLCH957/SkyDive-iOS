import AVFAudio
import SwiftUI
import UIKit
import UserNotifications

/// What to do once the page has closed. Setup needs the screen to itself.
enum SettingsStep { case signIn, router, pair, test, check, guide, forget }

enum ActionButton {
    static let steps = "In iPhone Settings, open Action Button, swipe to Shortcut and choose SkyDive, then Start a Call. Press it to start a call and again to end it. You can also say “Hey Siri, start SkyDive.”"
}

/// How answers sound. Kept on this phone.
enum SpeechChoice {
    static let speaks = "flight.speaks", better = "flight.betterVoice", listens = "flight.listensWhileSpeaking"
    static var aloud: Bool { UserDefaults.standard.bool(forKey: speaks) }
    /// The microphone stays open while SkyDive speaks.
    static var open: Bool { UserDefaults.standard.object(forKey: listens) as? Bool ?? true }
}

struct SettingsPage: View {
    let paired: Bool
    let signedIn: Bool
    let canSignIn: Bool
    let brain: Brain
    let use: (Brain) -> Void
    let go: (SettingsStep) -> Void
    let signOut: () -> Void
    let close: () -> Void
    @Environment(\.scenePhase) private var scene
    @State private var microphone = AVAudioApplication.shared.recordPermission
    @State private var alerts: UNAuthorizationStatus?
    @State private var choosing = false
    @State private var mix = RouterSetup.saved
    /// iOS hasn't asked yet, or hasn't said.
    private var unknown: Bool { alerts == nil || alerts == .notDetermined }

    var body: some View {
        FlightPage(title: "Settings", close: close) {
            SettingsSummary(paired: paired, signedIn: signedIn, muted: microphone == .denied, brain: brain)
            FlightSection {
                Status(title: "This iPhone", icon: "iphone", hue: .sky, state: paired ? "Paired" : "Pair", good: paired,
                    id: "settings.pair") { go(.pair) }
                Button { choosing = true } label: {
                    FlightRow(title: "Your AI", note: "\(brain.routed ? "Your own mix with \(mix.hands.name)" : "Skydive by OpenAI")", icon: "sparkles", hue: .lilac) { RowArrow() }
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("settings.brain")
                Status(title: LocalizedStringKey(brain.account), icon: "person.fill", hue: .mint, state: signedIn ? "Connected" : "Connect", good: signedIn,
                    id: "account") { go(canSignIn ? .signIn : paired ? .guide : .pair) }
                Status(title: "Microphone", note: microphone == .undetermined ? "iOS asks when you start your first call" : nil,
                    icon: "mic.fill", hue: .rose, state: microphone == .granted ? "On" : microphone == .denied ? "Turn on" : nil,
                    good: microphone == .granted ? true : microphone == .denied ? false : nil, leaves: true, id: "settings.mic",
                    action: AppSettings.open)
                Status(title: "Notifications", note: "So \(brain.name) can ask you things while you use other apps",
                    icon: "bell.fill", hue: .lilac,
                    state: alerts == .authorized ? "On" : unknown ? nil : "Turn on",
                    good: alerts == .authorized ? true : unknown ? nil : false, leaves: true, id: "notifications",
                    action: AppSettings.notifications)
            }
            SettingsVoice()
            SettingsRecording()
            SettingsAssistant()
            FlightSection {
                KeyboardChoice()
                DisclosureGroup { Text(ActionButton.steps) } label: {
                    FlightRow(title: "Action button", note: "Start a call with one press", icon: "button.programmable", hue: .sky)
                }
                .disclosureGroupStyle(FlightDisclosure()).accessibilityIdentifier("flight.action")
            }
            if paired {
                FlightSection(title: "Something not working?",
                    footer: "Checks use a local VPN that may disconnect another VPN. No screen sharing or call.") {
                    Step(title: "Check connection", note: "See if this iPhone can be controlled", icon: "antenna.radiowaves.left.and.right",
                        hue: .sky, id: "check") { go(.check) }
                    Step(title: "Test one tap", note: "Watch SkyDive tap a target", icon: "hand.tap.fill", hue: .lilac, id: "test") { go(.test) }
                    Step(title: "Pair again", note: "If iOS stopped accepting this pairing", icon: "link", hue: .mint, id: "settings.repair") { go(.pair) }
                    Step(title: "Setup guide", note: "Go through setup from the start", icon: "list.bullet", hue: .rose, id: "guide") { go(.guide) }
                    Outside(title: "Fix a problem", note: "Look up a code such as MD-31", icon: "wrench.and.screwdriver.fill", hue: .sky,
                        link: FlightFault.guide)
                }
            } else {
                FlightSection(title: "Something not working?") {
                    Step(title: "Setup guide", note: "Go through setup from the start", icon: "list.bullet", hue: .rose, id: "guide") { go(.guide) }
                    Outside(title: "Fix a problem", note: "Look up a code such as MD-31", icon: "wrench.and.screwdriver.fill", hue: .sky,
                        link: FlightFault.guide)
                }
            }
            SettingsPrivacy(paired: paired, signedIn: signedIn, brain: brain, forget: { go(.forget) }, signOut: signOut)
            FlightSection(title: "About", footer: "Maintained by Mas (MasLCH957). Fork of PallavAg/mobile-dive with MiniSkydive brain pieces (MiG-NJU/MiniSkydive, Apache-2.0). Interface adapted from JuanQuenga/skydive-ios (Apache-2.0).") {
                Outside(title: "GitHub", note: "MasLCH957/SkyDive-iOS", icon: "chevron.left.forwardslash.chevron.right", hue: .sky,
                    link: URL(string: "https://github.com/MasLCH957/SkyDive-iOS")!)
            }
            Text("SkyDive \(Bundle.main.version)").font(.footnote).foregroundStyle(FlightPalette.detail)
                .frame(maxWidth: .infinity).textSelection(.enabled)
        }
        .sheet(isPresented: $choosing, onDismiss: { mix = .saved }) {
            YourAIPage(brain: brain, use: use) { choosing = false }
        }
        .task(id: scene) {
            guard scene == .active else { return }
            microphone = AVAudioApplication.shared.recordPermission
            alerts = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }
}

/// The one answer most people open this page for.
private struct SettingsSummary: View {
    let paired: Bool
    let signedIn: Bool
    let muted: Bool
    let brain: Brain
    private var words: (title: LocalizedStringKey, note: LocalizedStringKey) {
        if !paired { return ("Set up this iPhone", "Pair it on Wi-Fi, then connect \(brain.account).") }
        if !signedIn { return ("Almost ready", "Connect \(brain.account) to start talking.") }
        if muted { return ("\(brain.name) can’t hear you", "Turn on the microphone to start talking.") }
        return ("Ready to go", "Start a call and say what you need.")
    }
    var body: some View {
        HStack(spacing: 16) {
            SkydiveEmblem(size: 64, compact: true)
            VStack(alignment: .leading, spacing: 3) {
                Text(words.title).font(.title2.weight(.bold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                Text(words.note).font(.subheadline).foregroundStyle(FlightPalette.detail)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6).padding(.top, 4)
    }
}

/// Something that is either in order or one tap from it.
private struct Status: View {
    let title: LocalizedStringKey
    var note: LocalizedStringKey?
    let icon: String
    let hue: FlightHue
    let state: LocalizedStringKey?
    /// Nil while there is nothing to say yet.
    let good: Bool?
    var leaves = false
    let id: String
    let action: () -> Void

    private var row: some View {
        FlightRow(title: title, note: good == true ? nil : note, icon: icon, hue: hue) {
            if let state {
                HStack(spacing: 6) {
                    if good == true { Image(systemName: "checkmark.circle.fill").accessibilityHidden(true) }
                    Text(state)
                    if good == false { RowArrow(leaves: leaves) }
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(good == true ? FlightPalette.sea : FlightPalette.action)
            }
        }
    }
    var body: some View {
        if good == false {
            Button(action: action) { row }.buttonStyle(RowButton()).accessibilityIdentifier("flight." + id)
        } else {
            row.accessibilityElement(children: .combine)
        }
    }
}

private struct KeyboardChoice: View {
    @AppStorage(TypingLayout.preference) private var selected = TypingLayout.defaultID
    @State private var choosing = false
    @State private var query = ""

    var body: some View {
        Button { choosing = true } label: {
            FlightRow(title: "Keyboard", note: LocalizedStringKey(TypingLayout.selected(selected).name),
                      icon: "keyboard", hue: .sky) { RowArrow() }
        }
        .buttonStyle(RowButton()).accessibilityIdentifier("flight.keyboard")
        .sheet(isPresented: $choosing, onDismiss: { query = "" }) {
            NavigationStack {
                List {
                    Section {
                        choice(.screen)
                    } footer: {
                        Text("Taps the keys you see. Slower, but works in any language.")
                    }
                    Section("Match your iPhone’s keyboard") {
                        ForEach(TypingLayout.layouts.filter {
                            query.isEmpty || $0.name.localizedStandardContains(query) || $0.id.hasPrefix(query.lowercased())
                        }) { choice($0) }
                    }
                }
                .navigationTitle("Keyboard")
                .searchable(text: $query, prompt: "Find a layout")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosing = false } } }
            }
        }
    }

    private func choice(_ layout: TypingLayout) -> some View {
        Button {
            selected = layout.id
            choosing = false
        } label: {
            HStack {
                Text(verbatim: layout.name).foregroundStyle(.primary)
                Spacer()
                if layout.id == selected { Image(systemName: "checkmark") }
            }
        }
        .accessibilityAddTraits(layout.id == selected ? .isSelected : [])
    }
}

private struct SettingsVoice: View {
    @AppStorage(SpeechChoice.speaks) private var speaks = false
    @AppStorage(SpeechChoice.listens) private var listens = true
    @AppStorage(GeminiChoice.engineKey) private var engine = VoiceEngine.ios.rawValue
    @State private var geminiSaved = GeminiVault.saved
    @State private var geminiNote: String?
    @State private var geminiModel = GeminiChoice.model
    @StateObject private var senseStore = SenseModelStore.shared
    @State private var senseNote: String?
    private var gemini: Bool { engine == VoiceEngine.gemini.rawValue }
    private var sense: Bool { engine == VoiceEngine.sensevoice.rawValue }
    private var voiceFooter: String {
        if gemini {
            return "Gemini Live hears you, sees your screen about once a second and speaks back over one connection. It uses your Gemini key and its quota; the free tier may run out. Applies from the next call, with Your own API."
        }
        if sense {
            return "SenseVoice hears you on this phone, offline, in Chinese and English; your configured API model sees the screen and acts. The model is downloaded once below and can be deleted any time."
        }
        return "iOS hears you on this phone; your configured API model sees the screen and acts."
    }
    var body: some View {
        FlightSection(title: "Voice",
            footer: voiceFooter) {
            ForEach(VoiceEngine.allCases) { choice in
                Button { pick(choice) } label: {
                    FlightRow(title: LocalizedStringKey(choice.name),
                              note: LocalizedStringKey(choice.note),
                              icon: choice.icon, hue: .rose) {
                        Image(systemName: engine == choice.rawValue ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(engine == choice.rawValue ? FlightPalette.sea : FlightPalette.detail.opacity(0.4))
                    }
                }
                .buttonStyle(RowButton())
                .accessibilityIdentifier("flight.engine." + choice.rawValue)
            }
            senseModelRows
            if gemini {
                Button { pasteGeminiKey() } label: {
                    FlightRow(title: "Gemini key", note: geminiSaved ? "Saved on this phone" : "Paste from clipboard",
                              icon: "key.fill", hue: .mint) { RowArrow() }
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.gemini.key")
                if geminiSaved {
                    Button(role: .destructive) {
                        GeminiVault.clear()
                        geminiSaved = false
                        geminiNote = "Gemini key removed."
                    } label: {
                        FlightRow(title: "Remove Gemini key", icon: "trash", hue: .rose)
                    }
                    .buttonStyle(RowButton()).accessibilityIdentifier("flight.gemini.clear")
                }
                HStack {
                    Text("Model").font(.body)
                    Spacer()
                    TextField("gemini-live-1", text: $geminiModel)
                        .multilineTextAlignment(.trailing).autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit { GeminiChoice.model = geminiModel }
                        .accessibilityIdentifier("flight.gemini.model")
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                if let geminiNote {
                    Text(verbatim: geminiNote).font(.footnote).foregroundStyle(FlightPalette.detail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.bottom, 8)
                }
            }
            SpeakSwitch()
            if speaks {
                Switch(title: "Listen while speaking", note: "Talk over the answers any time", icon: "ear.fill", hue: .rose, on: $listens)
            }
        }
        .onAppear {
            geminiSaved = GeminiVault.saved
            senseStore.refresh()
        }
    }
    private func pick(_ choice: VoiceEngine) {
        engine = choice.rawValue
        if choice == .sensevoice && !SenseModel.installed {
            senseNote = "Download the SenseVoice model below first, then start a call."
        } else {
            senseNote = nil
        }
    }
    @ViewBuilder private var senseModelRows: some View {
        switch senseStore.state {
        case .installed:
            FlightRow(title: "SenseVoice model",
                      note: LocalizedStringKey(senseInstalledNote),
                      icon: "checkmark.circle.fill", hue: .mint)
            Button(role: .destructive) {
                senseStore.delete()
                senseNote = "SenseVoice model deleted."
            } label: {
                FlightRow(title: "Delete SenseVoice model", icon: "trash", hue: .rose)
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("flight.sensevoice.delete")
        case .downloading(let fraction, let file):
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: senseProgressNote(fraction: fraction, file: file))
                    .font(.footnote).foregroundStyle(FlightPalette.detail)
                ProgressView(value: fraction)
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            Button(role: .destructive) { senseStore.cancel() } label: {
                FlightRow(title: "Cancel download", icon: "xmark.circle", hue: .rose)
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("flight.sensevoice.cancel")
        case .verifying:
            FlightRow(title: "SenseVoice model", note: "Verifying download…",
                      icon: "hourglass", hue: .sky)
        case .missing, .failed:
            Button { senseStore.download() } label: {
                FlightRow(title: "Download SenseVoice model",
                          note: "About 240 MB, Wi-Fi recommended. Stored on this phone only.",
                          icon: "arrow.down.circle", hue: .sky) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("flight.sensevoice.download")
        }
        if case .failed(let message) = senseStore.state {
            senseText(message)
        }
        if let senseNote {
            senseText(senseNote)
        }
    }
    private var senseInstalledNote: String {
        let mb = Double(SenseModel.diskBytes) / 1_000_000
        return String(format: "Downloaded, %.0f MB on this phone. Works offline.", mb)
    }
    private func senseProgressNote(fraction: Double, file: String) -> String {
        let percent = Int(fraction * 100)
        return "Downloading \(file) — \(percent)% of about 240 MB. Keep SkyDive open; Wi-Fi recommended."
    }
    private func senseText(_ message: String) -> some View {
        Text(verbatim: message).font(.footnote).foregroundStyle(FlightPalette.detail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.bottom, 8)
    }
    private func pasteGeminiKey() {
        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            geminiNote = "Copy your Gemini key first, then tap again."
            return
        }
        do {
            try GeminiVault.write(key)
            geminiSaved = true
            geminiNote = "Gemini key saved. It is only sent to Google."
        } catch {
            geminiNote = (error as? GlideError)?.message ?? "Couldn't save that key."
        }
    }
}

/// Record the shared screen inside SkyDive, since iOS system recording
/// stops when sharing starts.
private struct SettingsRecording: View {
    @AppStorage(RecordChoice.key) private var records = false
    var body: some View {
        FlightSection(title: "Recording",
            footer: "Records only while you share your screen, with your voice, and saves the video to Photos when sharing ends. Up to 30 minutes.") {
            Switch(title: "Record while sharing", note: "Save each session to Photos",
                icon: "record.circle", hue: .rose, on: $records)
                .accessibilityIdentifier("flight.record")
        }
    }
}

/// MiniSkydive pieces: marked screenshots, session memory, proactive
/// watching. Each has its own switch; only proactive costs anything.
private struct SettingsAssistant: View {
    @AppStorage(MarkChoice.key) private var marks = true
    @AppStorage(SessionMemory.switchKey) private var remembers = true
    @AppStorage(ProactiveChoice.key) private var proactive = false
    @State private var entries = SessionMemory.entries
    @State private var clearing = false
    var body: some View {
        FlightSection(title: "Assistant",
            footer: "Marked screenshots draw a faint coordinate grid and your last tap on the picture sent to the model only. Memory keeps short task summaries on this phone (never screenshots, keys or codes) so later calls remember your apps. Proactive watching checks big screen changes while idle — each check is a paid model request with a screenshot, at most six an hour.") {
            Switch(title: "Mark screenshots", note: "Grid and last tap, for the model only",
                icon: "grid", hue: .sky, on: $marks)
                .accessibilityIdentifier("flight.mark")
            Switch(title: "Remember sessions", note: "Short summaries, kept on this phone",
                icon: "brain", hue: .lilac, on: $remembers)
                .accessibilityIdentifier("flight.memory")
            if remembers && !entries.isEmpty {
                DisclosureGroup {
                    ForEach(entries.reversed()) { entry in
                        Text(verbatim: entry.text).font(.footnote)
                            .foregroundStyle(FlightPalette.detail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 2)
                    }
                    Button("Clear memory", role: .destructive) { clearing = true }
                        .font(.footnote.weight(.semibold))
                        .accessibilityIdentifier("flight.memory.clear")
                } label: {
                    FlightRow(title: "Saved summaries", note: "\(entries.count) kept, newest first", icon: "list.bullet", hue: .lilac)
                }
                .disclosureGroupStyle(FlightDisclosure())
            }
            Switch(title: "Proactive watching", note: "Speak up about calls and alerts. Costs per check",
                icon: "eye", hue: .mint, on: $proactive)
                .accessibilityIdentifier("flight.proactive")
        }
        .confirmationDialog("Clear saved summaries?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear memory", role: .destructive) {
                SessionMemory.clear()
                entries = []
            }
        }
        .onAppear { entries = SessionMemory.entries }
    }
}

/// Turning it on gets the voice ready. Nobody has to decide about that.
struct SpeakSwitch: View {
    @AppStorage(SpeechChoice.speaks) private var speaks = false
    private let voice = BetterVoice.shared
    var body: some View {
        Switch(title: "Speak replies", note: speaks ? LocalizedStringKey(voice.note) : "Hear the answers",
            icon: speaks ? "speaker.wave.2.fill" : "speaker.slash.fill", hue: .mint, on: $speaks)
            .monospacedDigit()
            .accessibilityIdentifier("flight.speak")
            .task(id: speaks) { if speaks { voice.get() } }
    }
}

struct Switch: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let icon: String
    let hue: FlightHue
    @Binding var on: Bool
    var body: some View {
        FlightRow(title: title, note: note, icon: icon, hue: hue) {
            Toggle(title, isOn: $on).labelsHidden().tint(FlightPalette.sea)
        }
    }
}

private struct Step: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let icon: String
    let hue: FlightHue
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            FlightRow(title: title, note: note, icon: icon, hue: hue) { RowArrow() }
        }
        .buttonStyle(RowButton()).accessibilityIdentifier("flight." + id)
    }
}

private struct Outside: View {
    let title: LocalizedStringKey
    var note: LocalizedStringKey?
    let icon: String
    let hue: FlightHue
    let link: URL
    var body: some View {
        Link(destination: link) {
            FlightRow(title: title, note: note, icon: icon, hue: hue) { RowArrow(leaves: true) }
        }
        .buttonStyle(RowButton())
    }
}

private struct SettingsPrivacy: View {
    let paired: Bool
    let signedIn: Bool
    let brain: Brain
    let forget: () -> Void
    let signOut: () -> Void
    @State private var leaving = false
    @State private var removing = false
    var body: some View {
        FlightSection(title: "Account and privacy",
            footer: brain.routed
                ? "What your calls send and cost is under Your AI. SkyDive is an independent app."
                : "Calls use your ChatGPT allowance. SkyDive is an independent app. Its experimental sign-in may appear as Codex.") {
            if signedIn {
                Button { leaving = true } label: {
                    FlightRow(title: "Sign out of \(brain.account)", icon: "rectangle.portrait.and.arrow.right", hue: .rose)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.logout")
                .confirmationDialog("Sign out of SkyDive?", isPresented: $leaving, titleVisibility: .visible) {
                    Button("Sign out", role: .destructive, action: signOut)
                }
            }
            if paired {
                Button { removing = true } label: {
                    FlightRow(title: "Remove pairing", icon: "trash.fill", hue: .rose)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.forget")
                .confirmationDialog("Remove the pairing and local VPN?", isPresented: $removing, titleVisibility: .visible) {
                    Button("Remove pairing", role: .destructive, action: forget)
                } message: {
                    Text("Skydive can’t control this iPhone until you pair again.")
                }
            }
        }
    }
}

private extension Bundle {
    var version: String {
        let read = { (key: String) in self.object(forInfoDictionaryKey: key) as? String ?? "" }
        return "\(read("CFBundleShortVersionString")) (\(read("CFBundleVersion")))"
    }
}
