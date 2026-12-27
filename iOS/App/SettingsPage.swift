import AVFAudio
import SwiftUI
import UIKit
import UserNotifications

/// What to do once the page has closed. Setup needs the screen to itself.
enum SettingsStep { case signIn, router, pair, test, check, guide, forget }

enum ActionButton {
    static var steps: String {
        L.t("In iPhone Settings, open Action Button, swipe to Shortcut and choose SkyDive, then Start a Call. Press it to start a call and again to end it. You can also say “Hey Siri, start SkyDive.”",
            "在 iPhone 设置中打开操作按钮，滑到快捷指令并选择 SkyDive，再选开始通话。按一下开始通话，再按一下结束。也可以说“嘿 Siri，启动 SkyDive”。")
    }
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
    @State private var versionTaps = 0
    @State private var showDevConsole = false
    @State private var exportedLog: ExportItem?
    @State private var mix = RouterSetup.saved
    @AppStorage(AppLanguage.key) private var uiLanguage = AppLanguage.system.rawValue
    /// iOS hasn't asked yet, or hasn't said.
    private var unknown: Bool { alerts == nil || alerts == .notDetermined }

    var body: some View {
        FlightPage(title: L.key("Settings", "设置"), close: close) {
            SettingsSummary(paired: paired, signedIn: signedIn, muted: microphone == .denied, brain: brain)
            FlightSection {
                Status(title: L.key("This iPhone", "这台 iPhone"), icon: "iphone", hue: .sky, state: paired ? L.key("Paired", "已配对") : L.key("Pair", "配对"), good: paired,
                    id: "settings.pair") { go(.pair) }
                Button { choosing = true } label: {
                    FlightRow(title: L.key("Your AI", "你的 AI"), note: LocalizedStringKey(brain.routed ? L.t("Your own mix with \(mix.hands.name)", "自选组合：\(mix.hands.name)") : L.t("Skydive by OpenAI", "OpenAI 的 Skydive")), icon: "sparkles", hue: .lilac) { RowArrow() }
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("settings.brain")
                Status(title: LocalizedStringKey(brain.account), icon: "person.fill", hue: .mint, state: signedIn ? L.key("Connected", "已连接") : L.key("Connect", "连接"), good: signedIn,
                    id: "account") { go(canSignIn ? .signIn : paired ? .guide : .pair) }
                Status(title: L.key("Microphone", "麦克风"), note: microphone == .undetermined ? L.key("iOS asks when you start your first call", "首次通话时 iOS 会询问") : nil,
                    icon: "mic.fill", hue: .rose, state: microphone == .granted ? L.key("On", "已开启") : microphone == .denied ? L.key("Turn on", "去开启") : nil,
                    good: microphone == .granted ? true : microphone == .denied ? false : nil, leaves: true, id: "settings.mic",
                    action: AppSettings.open)
                Status(title: L.key("Notifications", "通知"), note: L.key("So \(brain.name) can ask you things while you use other apps", "这样你用其他应用时 \(brain.name) 也能问你"),
                    icon: "bell.fill", hue: .lilac,
                    state: alerts == .authorized ? L.key("On", "已开启") : unknown ? nil : L.key("Turn on", "去开启"),
                    good: alerts == .authorized ? true : unknown ? nil : false, leaves: true, id: "notifications",
                    action: AppSettings.notifications)
            }
            SettingsLanguage()
            SettingsAppIcon()
            SettingsVoice()
            SettingsRecording()
            SettingsAssistant()
            FlightSection {
                KeyboardChoice()
                DisclosureGroup { Text(ActionButton.steps) } label: {
                    FlightRow(title: L.key("Action button", "操作按钮"), note: L.key("Start a call with one press", "一按开始通话"), icon: "button.programmable", hue: .sky)
                }
                .disclosureGroupStyle(FlightDisclosure()).accessibilityIdentifier("flight.action")
            }
            if paired {
                FlightSection(title: L.key("Something not working?", "遇到问题？"),
                    footer: L.key("Checks use a local VPN that may disconnect another VPN. No screen sharing or call.", "检查会使用本地 VPN，可能断开其他 VPN。不共享屏幕、不通话。")) {
                    Step(title: L.key("Check connection", "检查连接"), note: L.key("See if this iPhone can be controlled", "查看这台 iPhone 能否被控制"), icon: "antenna.radiowaves.left.and.right",
                        hue: .sky, id: "check") { go(.check) }
                    Step(title: L.key("Test one tap", "测试点按"), note: L.key("Watch SkyDive tap a target", "看 SkyDive 点按目标"), icon: "hand.tap.fill", hue: .lilac, id: "test") { go(.test) }
                    Step(title: L.key("Pair again", "重新配对"), note: L.key("If iOS stopped accepting this pairing", "如果 iOS 不再接受当前配对"), icon: "link", hue: .mint, id: "settings.repair") { go(.pair) }
                    Step(title: L.key("Setup guide", "设置引导"), note: L.key("Go through setup from the start", "从头走一遍设置"), icon: "list.bullet", hue: .rose, id: "guide") { go(.guide) }
                    Button { if let url = DevLog.exportFile() { exportedLog = ExportItem(url: url) } } label: {
                        FlightRow(title: L.key("Export diagnostic log", "导出诊断日志"), note: L.key("Share the task log and last report as a file", "把任务日志和上次报告导出为文件分享"), icon: "square.and.arrow.up", hue: .mint) { RowArrow() }
                    }
                    .buttonStyle(RowButton()).accessibilityIdentifier("settings.exportlog")
                    Outside(title: L.key("Fix a problem", "解决问题"), note: L.key("Look up a code such as MD-31", "查询 MD-31 这类代码"), icon: "wrench.and.screwdriver.fill", hue: .sky,
                        link: FlightFault.guide)
                }
            } else {
                FlightSection(title: L.key("Something not working?", "遇到问题？")) {
                    Step(title: L.key("Setup guide", "设置引导"), note: L.key("Go through setup from the start", "从头走一遍设置"), icon: "list.bullet", hue: .rose, id: "guide") { go(.guide) }
                    Button { if let url = DevLog.exportFile() { exportedLog = ExportItem(url: url) } } label: {
                        FlightRow(title: L.key("Export diagnostic log", "导出诊断日志"), note: L.key("Share the task log and last report as a file", "把任务日志和上次报告导出为文件分享"), icon: "square.and.arrow.up", hue: .mint) { RowArrow() }
                    }
                    .buttonStyle(RowButton()).accessibilityIdentifier("settings.exportlog")
                    Outside(title: L.key("Fix a problem", "解决问题"), note: L.key("Look up a code such as MD-31", "查询 MD-31 这类代码"), icon: "wrench.and.screwdriver.fill", hue: .sky,
                        link: FlightFault.guide)
                }
            }
            SettingsPrivacy(paired: paired, signedIn: signedIn, brain: brain, forget: { go(.forget) }, signOut: signOut)
            FlightSection(title: L.key("About", "关于"), footer: L.key("Maintained by Mas (MasLCH957). Fork of PallavAg/mobile-dive with MiniSkydive brain pieces (MiG-NJU/MiniSkydive, Apache-2.0). Interface adapted from JuanQuenga/skydive-ios (Apache-2.0).", "由 Mas（MasLCH957）维护。Fork 自 PallavAg/mobile-dive，加入 MiniSkydive 的大脑组件（MiG-NJU/MiniSkydive，Apache-2.0）。界面改编自 JuanQuenga/skydive-ios（Apache-2.0）。")) {
                Outside(title: "GitHub", note: "MasLCH957/SkyDive-iOS", icon: "chevron.left.forwardslash.chevron.right", hue: .sky,
                    link: URL(string: "https://github.com/MasLCH957/SkyDive-iOS")!)
            }
            Text("SkyDive \(Bundle.main.version)").font(.footnote).foregroundStyle(FlightPalette.detail)
                .frame(maxWidth: .infinity)
                .onTapGesture {
                    versionTaps += 1
                    if versionTaps >= 5 { versionTaps = 0; showDevConsole = true }
                }
                .sheet(isPresented: $showDevConsole) { DevConsole() }
                .sheet(item: $exportedLog) { item in
                    ActivityShare(items: [item.url]).presentationDetents([.medium, .large])
                }
        }
        .sheet(isPresented: $choosing, onDismiss: { mix = .saved }) {
            YourAIPage(brain: brain, use: use) { choosing = false }
        }
        .environment(\.locale, Locale(identifier: uiLanguage == AppLanguage.english.rawValue ? "en" : AppLanguage.current.chinese ? "zh-Hans" : "en"))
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
        if !paired { return (L.key("Set up this iPhone", "设置这台 iPhone"), L.key("Pair it on Wi-Fi, then connect \(brain.account).", "在 Wi-Fi 下配对，然后连接 \(brain.account)。")) }
        if !signedIn { return (L.key("Almost ready", "快好了"), L.key("Connect \(brain.account) to start talking.", "连接 \(brain.account) 即可开始对话。")) }
        if muted { return (L.key("\(brain.name) can’t hear you", "\(brain.name) 听不到你"), L.key("Turn on the microphone to start talking.", "开启麦克风即可开始对话。")) }
        return (L.key("Ready to go", "准备就绪"), L.key("Start a call and say what you need.", "开始通话，说出你需要什么。"))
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
            FlightRow(title: L.key("Keyboard", "键盘"), note: LocalizedStringKey(TypingLayout.selected(selected).name),
                      icon: "keyboard", hue: .sky) { RowArrow() }
        }
        .buttonStyle(RowButton()).accessibilityIdentifier("flight.keyboard")
        .sheet(isPresented: $choosing, onDismiss: { query = "" }) {
            NavigationStack {
                List {
                    Section {
                        choice(.screen)
                    } footer: {
                        Text(L.t("Taps the keys you see. Slower, but works in any language.", "点按屏幕上的按键。较慢，但任何语言都能用。"))
                    }
                    Section(L.t("Match your iPhone’s keyboard", "与你的 iPhone 键盘匹配")) {
                        ForEach(TypingLayout.layouts.filter {
                            query.isEmpty || $0.name.localizedStandardContains(query) || $0.id.hasPrefix(query.lowercased())
                        }) { choice($0) }
                    }
                }
                .navigationTitle(L.t("Keyboard", "键盘"))
                .searchable(text: $query, prompt: L.t("Find a layout", "查找布局"))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("Cancel", "取消")) { choosing = false } } }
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


/// Interface language and speech language are independent choices.
/// Both apply immediately; speech from the next call.
private struct SettingsLanguage: View {
    @AppStorage(AppLanguage.key) private var ui = AppLanguage.system.rawValue
    @AppStorage(SpeechLanguage.key) private var speech = SpeechLanguage.mandarin.rawValue
    var body: some View {
        FlightSection(title: L.key("Language", "语言"),
            footer: L.key("Interface language changes at once. Speech language is what SkyDive listens for and replies in, from the next call.",
                          "界面语言立即生效。语音语言是 SkyDive 聆听和回复的语言，下次通话起生效。")) {
            ForEach(AppLanguage.allCases) { choice in
                Button { ui = choice.rawValue } label: {
                    FlightRow(title: LocalizedStringKey(choice.name),
                              note: choice == .system ? L.key("Interface follows iOS", "界面跟随 iOS") : nil,
                              icon: "globe", hue: .sky) {
                        check(ui == choice.rawValue)
                    }
                }
                .buttonStyle(RowButton())
                .accessibilityIdentifier("flight.language.ui." + choice.rawValue)
            }
            ForEach(SpeechLanguage.allCases) { choice in
                Button { speech = choice.rawValue } label: {
                    FlightRow(title: LocalizedStringKey(choice.name),
                              note: LocalizedStringKey(choice.note),
                              icon: "mic", hue: .mint) {
                        check(speech == choice.rawValue)
                    }
                }
                .buttonStyle(RowButton())
                .accessibilityIdentifier("flight.language.speech." + choice.rawValue)
            }
        }
    }
    private func check(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(on ? FlightPalette.sea : FlightPalette.detail.opacity(0.4))
    }
}

/// Alternate app icons, all drawn from the SkyDive original. The
/// primary AppIcon is the Sky design, so the picker is three-way:
/// default Sky, Wave, Iridescent. (AppIconSky in the catalog is the
/// same Sky artwork, registered as an alternate for later.)
private struct SettingsAppIcon: View {
    /// CFBundleAlternateIcons key; nil is the primary icon.
    @State private var current: String? = UIApplication.shared.alternateIconName
    @State private var failure: String?
    @State private var busy = false

    private struct Choice: Identifiable {
        let id: String
        /// actool registers alternates under their appiconset names,
        /// so this is "AppIconWave" etc., not a short alias. nil is
        /// the primary icon.
        let alternateName: String?
        /// Ordinary imageset for the picker preview: appiconsets are
        /// compiled into Assets.car and UIImage(named:) cannot load
        /// them, which left Wave/Iridescent as blue placeholders.
        let preview: String
        let title: String
        let note: String
    }

    /// Builds before 2026-12-24 registered broken short aliases
    /// ("Wave"/"Iridescent"/"Sky") in a hand-written CFBundleIcons;
    /// iOS may still report one as the current alternate. Map them
    /// to the real names for the checkmark, while choose() still
    /// compares raw values so re-tapping repairs the Home Screen.
    private var normalizedCurrent: String? {
        switch current {
        case "Wave": return "AppIconWave"
        case "Iridescent": return "AppIconIridescent"
        case "Sky", "AppIconSky": return nil
        default: return current
        }
    }

    private var choices: [Choice] {
        [
            Choice(id: "sky", alternateName: nil, preview: "IconPreviewSky",
                   title: L.t("Sky (default)", "Sky 天空渐变（默认）"),
                   note: L.t("Sky-blue gradient background", "浅蓝天空渐变背景")),
            Choice(id: "wave", alternateName: "AppIconWave", preview: "IconPreviewWave",
                   title: L.t("Wave", "Wave 声波环"),
                   note: L.t("Sound-wave rings around the cloud", "云朵外加声波环")),
            Choice(id: "iridescent", alternateName: "AppIconIridescent", preview: "IconPreviewIridescent",
                   title: L.t("Iridescent", "Iridescent 虹彩星光"),
                   note: L.t("Cyan-to-violet sheen with a sparkle", "青紫虹彩加小星光")),
        ]
    }

    var body: some View {
        FlightSection(title: L.key("App Icon", "应用图标"),
            footer: L.key("iOS asks you to confirm each change. The new icon appears on the Home Screen right away.",
                          "每次切换 iOS 都会弹系统确认框，属正常现象。确认后主屏幕图标立即更换。")) {
            ForEach(choices) { choice in
                row(choice)
            }
            if !UIApplication.shared.supportsAlternateIcons {
                Text(L.t("This iPhone does not support alternate app icons.",
                         "这台 iPhone 不支持切换应用图标。"))
                    .font(.footnote).foregroundStyle(FlightPalette.detail)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .alert(L.t("Couldn’t change the icon", "图标切换失败"),
               isPresented: Binding(get: { failure != nil },
                                    set: { if !$0 { failure = nil } })) {
            Button(L.t("OK", "好"), role: .cancel) { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    private func row(_ choice: Choice) -> some View {
        let selected: Bool = normalizedCurrent == choice.alternateName
        return Button { choose(choice) } label: {
            HStack(spacing: 14) {
                preview(choice.preview)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: choice.title).font(.body.weight(.medium))
                    Text(verbatim: choice.note).font(.footnote)
                        .foregroundStyle(FlightPalette.detail)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? FlightPalette.sea : FlightPalette.detail.opacity(0.4))
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 64).contentShape(Rectangle())
        }
        .buttonStyle(RowButton())
        .disabled(busy || !UIApplication.shared.supportsAlternateIcons)
        .accessibilityIdentifier("flight.icon." + choice.id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Real artwork from the IconPreview* imagesets; SF Symbol
    /// placeholder only if an asset goes missing.
    @ViewBuilder
    private func preview(_ previewName: String) -> some View {
        if let image = UIImage(named: previewName) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
        } else {
            Image(systemName: "app.fill").font(.system(size: 30))
                .foregroundStyle(FlightPalette.action)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
        }
    }

    private func choose(_ choice: Choice) {
        guard !busy, current != choice.alternateName else { return }
        busy = true
        UIApplication.shared.setAlternateIconName(choice.alternateName) { error in
            DispatchQueue.main.async {
                busy = false
                if let error {
                    failure = error.localizedDescription
                } else {
                    current = UIApplication.shared.alternateIconName
                }
            }
        }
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
            return L.t("Gemini Live hears you, sees your screen about once a second and speaks back over one connection. It uses your Gemini key and its quota; the free tier may run out. Applies from the next call, with Your own API.",
                       "Gemini Live 通过一条连接听你说话、约每秒看一次屏幕并语音回复。它使用你的 Gemini 密钥和配额，免费额度可能用完。配合你自己的 API，下次通话起生效。")
        }
        if sense {
            return L.t("SenseVoice hears you on this phone, offline, in Chinese and English; your configured API model sees the screen and acts. The model is downloaded once below and can be deleted any time.",
                       "SenseVoice 在这台手机上离线听你说话，支持中文和英文；你配置的 API 模型看屏幕并执行操作。模型在下方下载一次，可随时删除。")
        }
        return L.t("iOS hears you on this phone; your configured API model sees the screen and acts.", "iOS 在这台手机上听你说话；你配置的 API 模型看屏幕并执行操作。")
    }
    var body: some View {
        FlightSection(title: L.key("Voice", "语音"),
            footer: LocalizedStringKey(voiceFooter)) {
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
                    FlightRow(title: L.key("Gemini key", "Gemini 密钥"), note: geminiSaved ? L.key("Saved on this phone", "已保存在本机") : L.key("Paste from clipboard", "从剪贴板粘贴"),
                              icon: "key.fill", hue: .mint) { RowArrow() }
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.gemini.key")
                if geminiSaved {
                    Button(role: .destructive) {
                        GeminiVault.clear()
                        geminiSaved = false
                        geminiNote = L.t("Gemini key removed.", "Gemini 密钥已移除。")
                    } label: {
                        FlightRow(title: L.key("Remove Gemini key", "移除 Gemini 密钥"), icon: "trash", hue: .rose)
                    }
                    .buttonStyle(RowButton()).accessibilityIdentifier("flight.gemini.clear")
                }
                HStack {
                    Text(L.t("Model", "模型")).font(.body)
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
                Switch(title: L.key("Listen while speaking", "说话时继续听"), note: L.key("Talk over the answers any time", "随时可以打断回答"), icon: "ear.fill", hue: .rose, on: $listens)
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
            senseNote = L.t("Download the SenseVoice model below first, then start a call.", "请先在下方下载 SenseVoice 模型，再开始通话。")
        } else {
            senseNote = nil
        }
    }
    @ViewBuilder private var senseModelRows: some View {
        switch senseStore.state {
        case .installed:
            FlightRow(title: L.key("SenseVoice model", "SenseVoice 模型"),
                      note: LocalizedStringKey(senseInstalledNote),
                      icon: "checkmark.circle.fill", hue: .mint)
            Button(role: .destructive) {
                senseStore.delete()
                senseNote = L.t("SenseVoice model deleted.", "SenseVoice 模型已删除。")
            } label: {
                FlightRow(title: L.key("Delete SenseVoice model", "删除 SenseVoice 模型"), icon: "trash", hue: .rose)
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("flight.sensevoice.delete")
        case .downloading(let fraction, let file):
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: senseProgressNote(fraction: fraction, file: file))
                    .font(.footnote).foregroundStyle(FlightPalette.detail)
                if !senseStore.detail.isEmpty {
                    Text(verbatim: senseDetailText(senseStore.detail))
                        .font(.footnote).foregroundStyle(FlightPalette.detail)
                }
                ProgressView(value: fraction)
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            Button {
                senseNote = nil
                senseStore.cancel()
            } label: {
                FlightRow(title: L.key("Pause", "暂停"), icon: "pause.circle", hue: .rose)
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("flight.sensevoice.pause")
        case .paused(let fraction, let file):
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: sensePausedNote(fraction: fraction, file: file))
                    .font(.footnote).foregroundStyle(FlightPalette.detail)
                ProgressView(value: fraction)
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            Button {
                senseNote = nil
                senseStore.resume()
            } label: {
                FlightRow(title: L.key("Resume download", "继续下载"), icon: "play.circle", hue: .sky) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("flight.sensevoice.resume")
            Button(role: .destructive) {
                senseStore.delete()
                senseNote = L.t("Partial SenseVoice download deleted.", "SenseVoice 未完成下载已删除。")
            } label: {
                FlightRow(title: L.key("Delete", "删除"), icon: "trash", hue: .rose)
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("flight.sensevoice.delete")
        case .verifying:
            FlightRow(title: L.key("SenseVoice model", "SenseVoice 模型"), note: L.key("Verifying download…", "正在校验下载…"),
                      icon: "hourglass", hue: .sky)
        case .missing, .failed:
            Button { senseStore.download() } label: {
                FlightRow(title: L.key("Download SenseVoice model", "下载 SenseVoice 模型"),
                          note: L.key("About 240 MB, Wi-Fi recommended. Stored on this phone only.", "约 240 MB，建议 Wi-Fi。仅保存在本机。"),
                          icon: "arrow.down.circle", hue: .sky) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("flight.sensevoice.download")
        }
        if case .failed(let message) = senseStore.state {
            senseText(senseFailureText(message))
        }
        if senseStore.canResume, let senseError: String = senseStore.lastError {
            senseText(senseFailureText(senseError))
        }
        if let senseNote {
            senseText(senseNote)
        }
    }
    private var senseInstalledNote: String {
        let mb = Double(SenseModel.diskBytes) / 1_000_000
        return String(format: L.t("Downloaded, %.0f MB on this phone. Works offline.", "已下载，在本机占 %.0f MB，可离线使用。"), mb)
    }
    private func senseProgressNote(fraction: Double, file: String) -> String {
        let percent: Int = Int(fraction * 100)
        return L.t("Downloading \(file) — \(percent)% of about 240 MB. Keep SkyDive open; Wi-Fi recommended.", "正在下载 \(file)——约 240 MB 的 \(percent)%。请保持 SkyDive 打开，建议使用 Wi-Fi。")
    }
    private func sensePausedNote(fraction: Double, file: String) -> String {
        let percent: Int = Int(fraction * 100)
        let bytes: Int64 = senseStore.downloadedBytes
        let megabytes: Double = Double(bytes) / 1_000_000
        let mbText: String = String(format: "%.0f", megabytes)
        return L.t("Download paused at \(mbText) MB (\(percent)% of about 240 MB, \(file)). Resume keeps your progress; Wi-Fi recommended.",
                   "下载已暂停，已下载 \(mbText) MB（约 240 MB 的 \(percent)%，\(file)）。继续下载会保留进度，建议使用 Wi-Fi。")
    }
    private func senseText(_ message: String) -> some View {
        Text(verbatim: message).font(.footnote).foregroundStyle(FlightPalette.detail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.bottom, 8)
    }
    private func senseDetailText(_ detail: String) -> String {
        switch detail {
        case "Connecting…": return L.t(detail, "正在连接…")
        case "Resuming…": return L.t(detail, "正在续传…")
        case "Still connecting… check network / proxy":
            return L.t(detail, "仍在连接…请检查网络/代理")
        case "No data from Hugging Face; trying mirror…":
            return L.t(detail, "Hugging Face 无数据，正在尝试镜像…")
        default: return detail
        }
    }
    /// SenseModelStore reports fixed English sentences; show them in the
    /// interface language. Unknown wording passes through unchanged.
    private func senseFailureText(_ message: String) -> String {
        switch message {
        case "Couldn't create the model folder.":
            return L.t(message, "无法创建模型文件夹。")
        case "The model download didn't finish. Try again on Wi-Fi.":
            return L.t(message, "模型下载未完成，请在 Wi-Fi 下重试。")
        case "Download failed. Try again on Wi-Fi.":
            return L.t(message, "下载失败，请在 Wi-Fi 下重试。")
        case "The download was interrupted. Your progress is kept; resume on Wi-Fi.":
            return L.t(message, "下载已中断，进度已保留；请在 Wi-Fi 下继续下载。")
        case "No data received for 25 seconds. Hugging Face may be unreachable on this network — check Wi-Fi/proxy (LocalDevVPN replaces your proxy VPN while connected), then resume. Your progress is kept.":
            return L.t(message, "25 秒未收到数据。当前网络可能无法访问 Hugging Face——请检查 Wi-Fi/代理（LocalDevVPN 连接时会顶掉你的代理 VPN），再继续下载。进度已保留。")
        case "The connection ended early. Your progress is kept; resume on Wi-Fi.":
            return L.t(message, "连接提前结束，进度已保留；请在 Wi-Fi 下继续下载。")
        default:
            break
        }
        let keptSuffix: String = " Your progress is kept; resume on Wi-Fi."
        if message.hasPrefix("Download failed: "), message.hasSuffix(keptSuffix) {
            let detail: String = String(message.dropFirst("Download failed: ".count).dropLast(keptSuffix.count))
            return L.t(message, "下载失败：\(detail) 进度已保留；请在 Wi-Fi 下继续下载。")
        }
        let httpPrefix: String = "Download failed (HTTP "
        let httpSuffix: String = "). Your progress is kept; resume on Wi-Fi."
        if message.hasPrefix(httpPrefix), message.hasSuffix(httpSuffix) {
            let code: String = String(message.dropFirst(httpPrefix.count).dropLast(httpSuffix.count))
            return L.t(message, "下载失败（HTTP \(code)），进度已保留；请在 Wi-Fi 下继续下载。")
        }
        let resumePrefix: String = "The download server wouldn't resume "
        let resumeSuffix: String = ". Try again on Wi-Fi."
        if message.hasPrefix(resumePrefix), message.hasSuffix(resumeSuffix) {
            let file: String = String(message.dropFirst(resumePrefix.count).dropLast(resumeSuffix.count))
            return L.t(message, "下载服务器无法续传 \(file)，请在 Wi-Fi 下重试。")
        }
        let writePrefix: String = "Couldn't write the model file: "
        if message.hasPrefix(writePrefix) {
            let detail: String = String(message.dropFirst(writePrefix.count))
            return L.t(message, "无法写入模型文件：\(detail)")
        }
        let savePrefix: String = "Couldn't save the download: "
        let saveSuffix: String = " Your progress is kept."
        if message.hasPrefix(savePrefix), message.hasSuffix(saveSuffix) {
            let detail: String = String(message.dropFirst(savePrefix.count).dropLast(saveSuffix.count))
            return L.t(message, "无法保存下载：\(detail) 进度已保留。")
        }
        let oversizeSuffix: String = " was larger than expected. It was deleted; try again on Wi-Fi."
        if message.hasPrefix("The downloaded "), message.hasSuffix(oversizeSuffix) {
            let file: String = String(message.dropFirst("The downloaded ".count).dropLast(oversizeSuffix.count))
            return L.t(message, "下载的 \(file) 大于预期，已删除；请在 Wi-Fi 下重试。")
        }
        let failedPrefix = "Download failed: "
        if message.hasPrefix(failedPrefix) {
            let detail = String(message.dropFirst(failedPrefix.count))
            return L.t(message, "下载失败：\(detail)")
        }
        let verifySuffix = " didn't verify. It was deleted; try again on Wi-Fi."
        if message.hasPrefix("The downloaded "), message.hasSuffix(verifySuffix) {
            let file = String(message.dropFirst("The downloaded ".count).dropLast(verifySuffix.count))
            return L.t(message, "下载的 \(file) 校验未通过，已删除；请在 Wi-Fi 下重试。")
        }
        return message
    }
    private func pasteGeminiKey() {
        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            geminiNote = L.t("Copy your Gemini key first, then tap again.", "请先复制 Gemini 密钥，再点按一次。")
            return
        }
        do {
            try GeminiVault.write(key)
            geminiSaved = true
            geminiNote = L.t("Gemini key saved. It is only sent to Google.", "Gemini 密钥已保存，只会发送给 Google。")
        } catch {
            geminiNote = (error as? GlideError)?.message ?? L.t("Couldn't save that key.", "无法保存该密钥。")
        }
    }
}

/// Record the shared screen inside SkyDive, since iOS system recording
/// stops when sharing starts.
private struct SettingsRecording: View {
    @AppStorage(RecordChoice.key) private var records = false
    var body: some View {
        FlightSection(title: L.key("Recording", "录制"),
            footer: L.key("Records only while you share your screen, with your voice, and saves the video to Photos when sharing ends. Up to 30 minutes.", "仅在共享屏幕时录制（含你的声音），共享结束保存到照片。最长 30 分钟。")) {
            Switch(title: L.key("Record while sharing", "共享时录制"), note: L.key("Save each session to Photos", "每次会话保存到照片"),
                icon: "record.circle", hue: .rose, on: $records)
                .accessibilityIdentifier("flight.record")
        }
    }
}

/// MiniSkydive pieces: marked screenshots, session memory, proactive
/// watching. Each has its own switch; only proactive costs anything.
private struct SettingsAssistant: View {
    @AppStorage(MarkChoice.key) private var marks = false
    @AppStorage(SessionMemory.switchKey) private var remembers = true
    @AppStorage(ExperienceStore.switchKey) private var learns = true
    @AppStorage(ProactiveChoice.key) private var proactive = false
    @AppStorage(SensitiveGate.key) private var sensitiveGate = false
    @AppStorage(VisionTools.anchorsKey) private var ocrAnchors = false
    @AppStorage("flight.telemetry") private var telemetry = true
    @AppStorage("flight.replyHistoryOn") private var replyHistory = true
    @AppStorage("flight.usage.budgetEnabled") private var budget = false
    @AppStorage(BringBack.key) private var bringBack = false
    @State private var entries = SessionMemory.entries
    @State private var lessons = ExperienceStore.entries
    @State private var clearing = false
    var body: some View {
        FlightSection(title: L.key("Assistant", "助手"),
            footer: L.key("Marked screenshots draw a faint coordinate grid and your last tap on the picture sent to the model only. Memory keeps short task summaries on this phone (never screenshots, keys or codes) so later calls remember your apps. Proactive watching checks big screen changes while idle — each check is a paid model request with a screenshot, at most six an hour. Learning from finished tasks makes one small paid text call after a task took two or more steps, and keeps only a short cue, lesson and evidence on this phone — never tools, system prompts or safety rules.", "标记截图只在发给模型的图片上画淡淡的坐标网格和你上次的点按位置。记忆在本机保存简短的任务摘要（绝不保存截图、密钥或验证码），让之后的通话记得你的应用。主动提醒在空闲时检查屏幕的大变化——每次检查都是一次带截图的付费模型请求，每小时最多六次。从已完成任务学习会在任务执行了两步以上后发起一次小的付费纯文本调用，只在本机保留简短的适用场景、经验与环境证据——绝不改动工具、系统提示或安全规则。")) {
            Switch(title: L.key("Mark screenshots", "标记截图"), note: L.key("Grid and last tap, for the model only", "网格与上次点按，仅给模型看"),
                icon: "grid", hue: .sky, on: $marks)
                .accessibilityIdentifier("flight.mark")
            Switch(title: L.key("Remember sessions", "记住会话"), note: L.key("Short summaries, kept on this phone", "简短摘要，保存在本机"),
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
                    Button(L.t("Clear memory", "清除记忆"), role: .destructive) { clearing = true }
                        .font(.footnote.weight(.semibold))
                        .accessibilityIdentifier("flight.memory.clear")
                } label: {
                    FlightRow(title: L.key("Saved summaries", "已保存摘要"), note: L.key("\(entries.count) kept, newest first", "保留 \(entries.count) 条，最新在前"), icon: "list.bullet", hue: .lilac)
                }
                .disclosureGroupStyle(FlightDisclosure())
            }
            Switch(title: L.key("Learn from finished tasks", "从已完成任务学习"), note: L.key("Keep short tips on this phone; one paid text call per finished task", "在本机保存简短经验；每个完成的任务一次付费文本调用"),
                icon: "sparkles", hue: .lilac, on: $learns)
                .accessibilityIdentifier("flight.experience")
            if learns && !lessons.isEmpty {
                DisclosureGroup {
                    ForEach(lessons.reversed()) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: entry.lesson).font(.footnote)
                                .foregroundStyle(FlightPalette.detail)
                            Text(verbatim: "\(entry.cue) · ✓\(entry.wins) ✗\(entry.misses)").font(.caption2)
                                .foregroundStyle(FlightPalette.detail)
                            Button(L.t("Forget this", "删除这条")) {
                                ExperienceStore.remove(entry.id)
                                lessons = ExperienceStore.entries
                            }
                            .font(.caption.weight(.semibold))
                            .accessibilityIdentifier("flight.experience.forget")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 2)
                    }
                    Button(L.t("Clear learned tips", "清除学到的经验"), role: .destructive) {
                        ExperienceStore.clear()
                        lessons = []
                    }
                    .font(.footnote.weight(.semibold))
                    .accessibilityIdentifier("flight.experience.clear")
                } label: {
                    FlightRow(title: L.key("Learned tips", "已学到的经验"), note: L.key("\(lessons.count) kept, newest first", "保留 \(lessons.count) 条，最新在前"), icon: "lightbulb", hue: .lilac)
                }
                .disclosureGroupStyle(FlightDisclosure())
            }
            Switch(title: L.key("Proactive watching", "主动提醒"), note: L.key("Speak up about calls and alerts. Costs per check", "来电和提醒时主动开口。每次检查收费"),
                icon: "eye", hue: .mint, on: $proactive)
                .accessibilityIdentifier("flight.proactive")
            Switch(title: L.key("Sensitive app gate", "敏感应用闸门"), note: L.key("Banking and payment apps need your takeover", "银行与支付类应用需你接管"),
                icon: "lock.shield", hue: .rose, on: $sensitiveGate)
                .accessibilityIdentifier(SensitiveGate.key)
            Switch(title: L.key("OCR text anchors", "OCR 文字锚点"), note: L.key("On-device text positions for the model, free", "本机识别文字位置给模型，免费"),
                icon: "text.viewfinder", hue: .sky, on: $ocrAnchors)
                .accessibilityIdentifier("flight.ocr")
            Switch(title: L.key("Reply history", "回复历史"), note: L.key("Keep recent replies on this phone", "在本机保留最近的回复"),
                icon: "text.bubble", hue: .lilac, on: $replyHistory)
                .accessibilityIdentifier("flight.replyHistory")
            Switch(title: L.key("Local telemetry", "本地遥测"), note: L.key("Task success and latency, on this phone only", "任务成功率与延迟，仅保存在本机"),
                icon: "chart.bar", hue: .mint, on: $telemetry)
                .accessibilityIdentifier("flight.telemetry")
            Switch(title: L.key("Bring previous app back", "切回上一个应用"), note: L.key("After you answer here, return to where it was working", "在此回答后，回到它刚才工作的应用"),
                icon: "arrow.uturn.backward", hue: .sky, on: $bringBack)
                .accessibilityIdentifier("flight.bringBack")
            Switch(title: L.key("Monthly budget cap", "月预算上限"), note: L.key("Track usage in the local ledger", "在本地账本中记录用量"),
                icon: "dollarsign.circle", hue: .sky, on: $budget)
                .accessibilityIdentifier("flight.budget")
            FlightRow(title: L.key("Usage this month", "本月用量"),
                      note: LocalizedStringKey(usageNote), icon: "list.bullet.rectangle", hue: .sky)
        }
        .confirmationDialog(L.t("Clear saved summaries?", "清除已保存摘要？"), isPresented: $clearing, titleVisibility: .visible) {
            Button(L.t("Clear memory", "清除记忆"), role: .destructive) {
                SessionMemory.clear()
                entries = []
            }
        }
        .onAppear {
            entries = SessionMemory.entries
            lessons = ExperienceStore.entries
            // Pulls a pre-v2 safety-gate choice into the new key so the
            // switch shows the migrated value instead of a silent "off".
            sensitiveGate = SensitiveGate.enabled
        }
    }
    private var usageNote: String {
        let summary = UsageLedger.monthSummary()
        let cost: String = summary.costUSD > 0
            ? String(format: "$%.2f", summary.costUSD) : L.t("cost unknown", "费用未知")
        return L.t("\(summary.requests) requests · \(summary.totalTokens) tokens · \(cost)",
                   "\(summary.requests) 次请求 · \(summary.totalTokens) tokens · \(cost)")
    }
}

/// Turning it on gets the voice ready. Nobody has to decide about that.
struct SpeakSwitch: View {
    @AppStorage(SpeechChoice.speaks) private var speaks = false
    private let voice = BetterVoice.shared
    var body: some View {
        Switch(title: L.key("Speak replies", "语音播报回答"), note: speaks ? LocalizedStringKey(voice.note) : L.key("Hear the answers", "听回答"),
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
        FlightSection(title: L.key("Account and privacy", "账号与隐私"),
            footer: brain.routed
                ? L.key("What your calls send and cost is under Your AI. SkyDive is an independent app.", "通话发送什么、花多少钱，见你的 AI。SkyDive 是独立应用。")
                : L.key("Calls use your ChatGPT allowance. SkyDive is an independent app. Its experimental sign-in may appear as Codex.", "通话使用你的 ChatGPT 额度。SkyDive 是独立应用，其实验性登录可能显示为 Codex。")) {
            if signedIn {
                Button { leaving = true } label: {
                    FlightRow(title: L.key("Sign out of \(brain.account)", "退出 \(brain.account)"), icon: "rectangle.portrait.and.arrow.right", hue: .rose)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.logout")
                .confirmationDialog(L.t("Sign out of SkyDive?", "退出 SkyDive？"), isPresented: $leaving, titleVisibility: .visible) {
                    Button(L.t("Sign out", "退出登录"), role: .destructive, action: signOut)
                }
            }
            if paired {
                Button { removing = true } label: {
                    FlightRow(title: L.key("Remove pairing", "移除配对"), icon: "trash.fill", hue: .rose)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.forget")
                .confirmationDialog(L.t("Remove the pairing and local VPN?", "移除配对和本地 VPN？"), isPresented: $removing, titleVisibility: .visible) {
                    Button(L.t("Remove pairing", "移除配对"), role: .destructive, action: forget)
                } message: {
                    Text(L.t("Skydive can’t control this iPhone until you pair again.", "重新配对前 SkyDive 无法控制这台 iPhone。"))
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
