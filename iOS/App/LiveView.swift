import AVFAudio
import SwiftUI
import UIKit

/// A single owner-initiated path from local setup to live sharing. Opening a
/// sheet, closing Safari or returning from Settings never starts a session.
struct LiveView: View {
    @ObservedObject var model: FlightLive
    @ObservedObject var setup: FlightModel
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: Panel?
    @State private var page: AuthorizationPage?
    @State private var afterSheet: SettingsStep?
    @State private var showTest = false
    @AppStorage("flight.completedSetup") private var completedSetup = false
    @AppStorage(RecordChoice.key) private var records = false
    @AppStorage(AppLanguage.key) private var uiLanguage = AppLanguage.system.rawValue
    @State private var pendingCheck = false
    @State private var draft = ""
    /// Whole spins of the cloud, one for each tap.
    @State private var turns = 0.0
    @FocusState private var writing: Bool
    @State private var micDenied = AVAudioApplication.shared.recordPermission == .denied

    private enum Panel: String, Identifiable {
        case settings = "Settings"
        case help = "How it works"
        case router = "Your API"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .settings: return L.t("Settings", "设置")
            case .help: return L.t("How it works", "使用方法")
            case .router: return L.t("Your API", "你的 API")
            }
        }
    }

    private var idle: Bool {
        model.phase == .idle && !model.signingIn && !setup.busy && !setup.pairing
    }
    private var shouldCheck: Bool {
        setup.paired && !model.signedIn && !model.readyForLogin
    }
    private var guided: Bool {
        guard !live else { return false }
        if model.supportStep != .idle { return true }
        guard model.phase == .idle || model.checking else { return false }
        return !completedSetup || !setup.paired || !model.signedIn || model.needsPairing || setup.repairSuggested
    }
    private var live: Bool { model.phase == .live }
    private var interrupted: Bool { idle && model.fault != nil }
    private var level: Double {
        model.level.isFinite ? max(0, min(1, Double(model.level))) : 0
    }
    private var paused: Bool { sheet != nil || page != nil || showTest || scene != .active }
    private var answer: String? {
        guard idle, setup.paired, model.signedIn, !interrupted, !micDenied,
            let text = model.lastAnswer, !text.isEmpty
        else { return nil }
        return text
    }
    /// What Skydive said last, while the call is open.
    private var said: String? {
        guard live, model.ask == nil, let text = model.lastAnswer, !text.isEmpty else { return nil }
        return text
    }
    private func send() {
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, model.reply(words) else { return }
        draft = ""
        writing = false
    }
    /// Set up, between calls, with nothing to fix.
    private var settled: Bool {
        idle && !interrupted && setup.paired && model.signedIn && !micDenied
    }
    private var elapsed: String {
        String(format: "%d:%02d", model.activeSeconds / 60, model.activeSeconds % 60)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header.padding(.horizontal, 18).padding(.top, 6)
                if guided {
                    FlightGuide(
                        model: model, device: setup,
                        finish: {
                            pendingCheck = false
                            model.dismissError()
                            completedSetup = true
                        }, test: { showTest = true }, router: { sheet = .router })
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            orb
                            message
                            if typeSize.isAccessibilitySize { disclosure }
                        }
                        .frame(maxWidth: 380).frame(maxWidth: .infinity)
                        .padding(.horizontal, 24).padding(.vertical, 18)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .defaultScrollAnchor(.center, for: .alignment)
                    VStack(spacing: 14) {
                        HStack(spacing: 10) {
                            recordButton
                            if live { pauseButton }
                        }
                        action
                        if !typeSize.isAccessibilitySize { disclosure }
                    }
                    .frame(maxWidth: 380)
                    .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 16)
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(FlightPalette.ink)
            .background { FlightSky() }
            .animation(reduced ? nil : .smooth(duration: 0.32), value: model.phase)
            .toolbar(.hidden, for: .navigationBar)
            // The touch probe requires its window's root controller to be free
            // of presented controllers. Push it only after the sheet is gone.
            .navigationDestination(isPresented: $showTest) {
                FlightView(model: setup)
                    .navigationTitle(L.t("Test one tap", "测试点按"))
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarBackButtonHidden(setup.busy || setup.pairing)
                    .toolbar(.visible, for: .navigationBar)
            }
        }
        .preferredColorScheme(.light)
        .environment(\.locale, Locale(identifier: uiLanguage == AppLanguage.english.rawValue ? "en" : AppLanguage.current.chinese ? "zh-Hans" : "en"))
        .tint(FlightPalette.action)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.75), trigger: live) { was, now in !was && now }
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.85), trigger: live) { was, now in was && !now }
        .sheet(item: $sheet, onDismiss: finishSheet) { panel in
            Group {
                switch panel {
                case .settings:
                    SettingsPage(
                        paired: setup.paired, signedIn: model.signedIn, canSignIn: setup.paired && (model.readyForLogin || model.brain.routed),
                        brain: model.brain, use: model.use,
                        go: { step in
                            afterSheet = step
                            sheet = nil
                        }, signOut: model.signOut, close: { sheet = nil })
                case .help: HelpPage { sheet = nil }
                case .router:
                    RouterPage(connect: {
                        afterSheet = .router
                        sheet = nil
                    }, paste: { key in
                        let trouble = await model.connect(key: key)
                        if trouble == nil { sheet = nil }
                        return trouble
                    }, close: { sheet = nil })
                }
            }
            .preferredColorScheme(.light)
        }
        .onChange(of: setup.paired) { _, paired in
            model.pairingChanged()
            pendingCheck = paired
            completedSetup = false
        }
        .onAppear {
            // Setup often ends in a restart. Pick it up where it stopped.
            if setup.paired && !completedSetup { pendingCheck = true }
        }
        .onChange(of: setup.pairingRevision) { _, _ in
            // A successful replacement keeps paired == true. It must still
            // invalidate the previous session and verify the new trust.
            model.pairingChanged()
            completedSetup = false
            pendingCheck = true
        }
        .onChange(of: model.needsPairing) { _, needed in
            if needed { completedSetup = false }
        }
        .task(id: pendingCheck && scene == .active && idle && sheet == nil && !showTest) {
            guard pendingCheck, setup.paired, scene == .active, idle, sheet == nil, !showTest else { return }
            // Returning from Settings can produce more than one activation.
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard pendingCheck, setup.paired, scene == .active, idle, sheet == nil, !showTest,
                UIApplication.shared.isProtectedDataAvailable
            else { return }
            pendingCheck = false
            model.checkConnection()
        }
        .onChange(of: CallRequest.shared.asked != nil && scene == .active, initial: true) { _, waiting in
            if waiting, CallRequest.shared.take() { Task { await pressed() } }
        }
        .onChange(of: model.supportStep) { _, step in
            if step == .offer { completedSetup = false }
        }
        .onChange(of: scene) { _, phase in
            if phase == .active { micDenied = AVAudioApplication.shared.recordPermission == .denied }
        }
        .onChange(of: model.account.browserURL) { _, url in
            page = url.map { AuthorizationPage(url: $0) }
        }
        .sheet(
            item: $page,
            onDismiss: {
                if model.account.browserURL != nil { model.cancelSignIn() }
            }
        ) { login in
            LoginSheet(url: login.url).ignoresSafeArea()
        }
    }

    private var header: some View {
        // Legacy top bar: plain icon buttons flanking a centered mark + name.
        HStack {
            tool(.help, "questionmark.circle")
            Spacer(minLength: 4)
            HStack(spacing: 7) {
                Image("SkydiveMark").resizable().frame(width: 23, height: 23).accessibilityHidden(true)
                Text("SkyDive").font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.72)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 4)
            if guided && setup.paired && model.signedIn && model.supportStep != .offer && !model.needsPairing
                && !setup.repairSuggested
            {
                Button {
                    pendingCheck = false
                    model.dismissError()
                    completedSetup = true
                } label: {
                    Image(systemName: "xmark").font(.title3).padding(12)
                }.buttonStyle(.plain)
                    .disabled(!idle).opacity(idle ? 1 : 0).accessibilityHidden(!idle)
                    .accessibilityLabel(L.t("Close setup", "关闭设置引导")).accessibilityIdentifier("flight.skip")
            } else {
                tool(.settings, "gearshape")
            }
        }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
    private func tool(_ panel: Panel, _ icon: String) -> some View {
        Button {
            sheet = panel
        } label: {
            Image(systemName: icon).font(.title3).padding(12)
        }
        .buttonStyle(.plain)
        .disabled(!idle).opacity(idle ? 1 : 0).accessibilityHidden(!idle)
        .accessibilityLabel(panel.label)
        .accessibilityIdentifier(panel == .settings ? "flight.settings" : "flight.help")
    }
    private var orb: some View {
        let size: CGFloat = typeSize.isAccessibilitySize ? 108 : answer != nil || interrupted ? 140 : live && (said != nil || model.ask != nil) ? 128 : 180
        return FlightCloud(
            symbol: interrupted ? "exclamationmark" : nil,
            level: model.pausedCall ? 0 : level, live: live && !model.pausedCall, moving: !idle && !model.pausedCall, paused: paused || model.pausedCall
        )
        .frame(width: size, height: size)
        .contentShape(Circle())
        .rotationEffect(.degrees(turns * 360))
        .onTapGesture {
            reset()
            withAnimation(reduced ? nil : .spring(duration: 0.7, bounce: 0.32)) { turns += 1 }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: turns)
        .modifier(FlightBob(on: idle && !interrupted && !paused))
        .padding(.bottom, 28)
    }
    /// Put away the last answer, error or check and return to "Ready when you are".
    private func reset() {
        guard idle else { return }
        withAnimation(reduced ? nil : .smooth(duration: 0.32)) { model.clear() }
    }

    private var headline: String {
        if setup.pairing || setup.busy { return setup.title }
        if model.signingIn { return L.t("Finish signing in", "完成登录") }
        switch model.phase {
        case .idle:
            if interrupted, let fault = model.fault { return fault.title }
            if !setup.paired { return setup.title.isEmpty ? L.t("Your iPhone, by voice", "用语音控制你的 iPhone") : setup.title }
            if model.checked { return L.t("Controls verified", "控制已验证") }
            if shouldCheck { return L.t("Check iPhone controls", "检查手机控制") }
            if !model.signedIn { return L.t("Connect your account", "连接你的账号") }
            if micDenied { return L.t("Microphone is off", "麦克风未开启") }
            return L.t("Ready when you are", "准备好了")
        case .waking, .connecting: return model.checking ? L.t("Checking controls", "正在检查控制") : L.t("Warming up", "准备中")
        case .sharing: return L.t("Share your screen", "共享你的屏幕")
        case .live: return model.pausedCall ? L.t("Paused", "已暂停") : model.ask == nil ? L.t("I’m listening", "我在听") : L.t("Allow this step?", "允许这一步吗？")
        case .testing: return L.t("Checking controls", "正在检查控制")
        case .stopping: return model.status.isEmpty ? L.t("Ending session", "正在结束") : L.t("Warming up", "准备中")
        }
    }
    private var detail: String {
        if setup.pairing || setup.busy { return setup.info }
        if model.signingIn { return L.t("Return here after approving in Safari.", "在 Safari 批准后回到这里。") }
        if interrupted { return model.fault?.message ?? "" }
        if !model.status.isEmpty && model.phase != .idle { return model.status }
        switch model.phase {
        case .idle:
            if !setup.paired {
                return setup.info.isEmpty
                    ? L.t("Join trusted Wi-Fi. Pair this iPhone to let Skydive tap, swipe and type.", "连接可信 Wi-Fi 并配对这台 iPhone，让 SkyDive 能点按、滑动和输入。") : setup.info
            }
            if shouldCheck { return L.t("Check that iOS can open apps and handle taps before you sign in.", "登录前先检查 iOS 能否打开应用和处理点按。") }
            if !model.signedIn { return L.t("This iPhone is ready. Connect your account to use Skydive.", "这台 iPhone 已就绪，连接账号即可使用 SkyDive。") }
            if micDenied { return L.t("Allow microphone access for SkyDive in Settings.", "请在系统设置中允许 SkyDive 使用麦克风。") }
            if model.checked { return L.t("Your iPhone is ready. SkyDive local tunnel is off.", "你的 iPhone 已就绪，SkyDive 本地隧道未启用。") }
            return L.t("Say what you need when the Home Screen appears.", "回到主屏幕后，说出你需要什么。")
        case .sharing: return L.t("Turn on Microphone, choose Share Entire Screen, then close the panel.", "打开麦克风，选择共享整个屏幕，然后关闭面板。")
        case .live: return model.pausedCall ? L.t("Sharing stays on. Tap Resume when you want SkyDive to listen again.", "共享保持开启。点继续，SkyDive 会重新开始听。") : L.t("Use any app while I work. Come back here to reply or stop.", "我工作时你可以用任何应用，回来这里回复或停止。")
        case .waking, .connecting: return L.t("Keep SkyDive open.", "请保持 SkyDive 打开。")
        case .testing: return L.t("Keep this screen visible.", "请保持此屏幕可见。")
        case .stopping: return L.t("Closing the microphone and screen share.", "正在关闭麦克风和屏幕共享。")
        }
    }
    @ViewBuilder private var message: some View {
        VStack(spacing: 10) {
            if let answer {
                let long = answer.count > 140
                Text(verbatim: answer).font(long ? .body : .title2.weight(.semibold)).lineSpacing(long ? 4 : 0)
                    .multilineTextAlignment(long ? .leading : .center)
                    .textSelection(.enabled).privacySensitive()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 24).padding(.vertical, 20)
                    .flightCard()
                    .accessibilityAction(named: L.t("Clear answer", "清除回答"), reset)
                    .accessibilityIdentifier("flight.answer")
            } else {
                Text(headline).font(.system(size: 30, weight: .bold)).tracking(-0.9)
                    .accessibilityAddTraits(.isHeader)
                if let ask = model.ask, live {
                    consent(ask)
                } else if let said {
                    Text(verbatim: said).font(.title3.weight(.medium)).lineSpacing(3).privacySensitive()
                        .padding(.horizontal, 20).padding(.vertical, 16)
                        .flightCard()
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("flight.said")
                } else if settled && !model.checked && !typeSize.isAccessibilitySize {
                    Text(detail).font(.body).foregroundStyle(FlightPalette.detail)
                        .lineLimit(1).minimumScaleFactor(0.6)
                } else {
                    Text(detail).font(.body).foregroundStyle(FlightPalette.detail).lineSpacing(3)
                        .frame(maxWidth: 320).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                }
                if settled && !model.checked {
                    SpeakSwitch().multilineTextAlignment(.leading).flightCard(radius: 22)
                        .frame(maxWidth: 330).padding(.top, 14)
                }
                if interrupted, let fault = model.fault {
                    FaultSteps(fault: fault).padding(.top, 10)
                    HStack(spacing: 28) {
                        FaultDetailsButton(fault: fault, report: model.report)
                        Button(L.t("Dismiss", "忽略"), action: model.dismissError)
                            .buttonStyle(FlightTextButton()).accessibilityIdentifier("flight.dismiss")
                    }
                } else if live {
                    HStack(spacing: 7) {
                        Circle().fill(FlightPalette.sea).frame(width: 7, height: 7)
                        Text(elapsed).font(.subheadline.weight(.semibold).monospacedDigit())
                    }.padding(.vertical, 7).padding(.horizontal, 12)
                        .foregroundStyle(FlightPalette.sea).background(.white.opacity(0.85), in: Capsule())
                }
            }
        }
    }

    private func consent(_ ask: OwnerAsk) -> some View {
        VStack(spacing: 14) {
            Text(verbatim: ask.text).font(.title3.weight(.medium)).lineSpacing(3).privacySensitive()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("flight.ask")
            HStack(spacing: 12) {
                Button(L.t("Don’t Allow", "不允许")) { model.allow(false) }.buttonStyle(FlightButton(.quiet))
                    .accessibilityIdentifier("flight.deny")
                Button(L.t("Allow", "允许")) { model.allow(true) }.buttonStyle(FlightButton())
                    .accessibilityIdentifier("flight.allow")
            }
        }
        .padding(18)
        .flightCard()
    }
    private var answering: some View {
        HStack(spacing: 8) {
            TextField(L.t("Reply to \(model.brain.name)", "回复 \(model.brain.name)"), text: $draft, axis: .vertical).lineLimit(1...4)
                .focused($writing).submitLabel(.send).multilineTextAlignment(.leading)
                .onChange(of: draft) { _, text in
                    if text.hasSuffix("\n") { send() }
                }
                .padding(.leading, 18).padding(.vertical, 12)
                .accessibilityIdentifier("flight.reply")
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(FlightPalette.action, in: Circle())
                    .frame(width: 46, height: 46).contentShape(Circle())
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.35 : 1)
            .accessibilityLabel(L.t("Send", "发送")).accessibilityIdentifier("flight.send").padding(.trailing, 4)
        }
        .background(.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(FlightPalette.ink.opacity(0.1), lineWidth: 1))
    }

    /// The recording switch, where Start talking is. Same state as the
    /// Settings switch; flipping it mid-session starts or stops the
    /// recording right away (Capture follows the switch).
    private var recordButton: some View {
        Button { records.toggle() } label: {
            HStack(spacing: 7) {
                Circle().fill(records ? Color.red : FlightPalette.detail.opacity(0.45))
                    .frame(width: 9, height: 9)
                Text(records ? L.t("Recording on", "录制中") : L.t("Record", "录制"))
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(records ? Color.red : FlightPalette.detail)
            .padding(.vertical, 8).padding(.horizontal, 16)
            .background(.white.opacity(0.85), in: Capsule())
            .overlay(Capsule().stroke(records ? Color.red.opacity(0.5) : FlightPalette.ink.opacity(0.12), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(records ? L.t("Recording on. Tap to turn off", "录制中，点按关闭") : L.t("Record while sharing. Tap to turn on", "共享时录制，点按开启"))
        .accessibilityIdentifier("flight.record.toggle")
        .sensoryFeedback(.impact(weight: .light), trigger: records)
    }

    /// Legacy white capsule: pause a live call without ending it.
    private var pauseButton: some View {
        Button { model.togglePause() } label: {
            HStack(spacing: 7) {
                Image(systemName: model.pausedCall ? "play.fill" : "pause.fill")
                    .font(.subheadline.weight(.semibold))
                Text(model.pausedCall ? L.t("Resume", "继续") : L.t("Pause", "暂停"))
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(FlightPalette.ink)
            .padding(.vertical, 8).padding(.horizontal, 16)
            .background(.white.opacity(0.92), in: Capsule())
            .overlay(Capsule().stroke(FlightPalette.ink.opacity(0.14), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.pausedCall ? L.t("Resume listening and acting", "继续听和操作") : L.t("Pause listening and acting, keep sharing", "暂停听和操作，保持共享"))
        .accessibilityIdentifier("flight.pause.toggle")
        .sensoryFeedback(.impact(weight: .light), trigger: model.pausedCall)
    }

    @ViewBuilder private var action: some View {
        if live && model.ask == nil { answering }
        if !idle {
            primary(
                live ? L.t("Stop \(model.brain.name)", "停止 \(model.brain.name)") : L.t("Cancel", "取消"), icon: live ? "stop.fill" : "xmark", id: "stop", secondary: true
            ) {
                if setup.pairing || setup.busy {
                    setup.stop()
                } else if model.signingIn {
                    model.cancelSignIn()
                } else {
                    model.stop()
                }
            }.disabled(model.phase == .stopping || model.supportStep == .installing)
        } else if interrupted, let fault = model.fault, fault.fix == .appSettings {
            primary(L.t("Open Settings", "打开设置"), icon: "gearshape", id: "settings.open", perform: AppSettings.open)
        } else if interrupted, let fault = model.fault, fault.fix == .pair {
            primary(L.t("Pair again", "重新配对"), icon: "link", id: "repair", perform: setup.pair)
        } else if !setup.paired {
            primary(L.t("Pair this iPhone", "配对这台 iPhone"), icon: "iphone", id: "pair", perform: setup.pair)
        } else if shouldCheck {
            primary(L.t("Check connection", "检查连接"), icon: "checkmark.circle", id: "verify", perform: model.checkConnection)
        } else if !model.signedIn {
            primary(L.t("Connect \(model.brain.account)", "连接 \(model.brain.account)"), icon: "arrow.up.right", id: "connect") { if model.brain.routed { sheet = .router } else { model.signIn() } }
        } else if micDenied {
            primary(L.t("Open Settings", "打开设置"), icon: "gearshape", id: "microphone", perform: AppSettings.open)
        } else {
            Button(action: model.start) {
                Label(interrupted ? L.t("Try again", "重试") : model.brain.routed ? L.t("Start talking", "开始对话") : L.t("Start Skydive", "启动 SkyDive"), systemImage: interrupted ? "arrow.clockwise" : "mic.fill")
            }
            .buttonStyle(FlightButton(large: true)).accessibilityIdentifier("flight.start")
        }
    }
    private func primary(
        _ name: String, icon: String, id: String, secondary: Bool = false,
        perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(
                    secondary && !live ? FlightPalette.ink : .white
                )
                .accessibilityHidden(true)
                Text(name)
            }
        }
        .buttonStyle(FlightButton(live ? .danger : secondary ? .quiet : .primary))
        .accessibilityIdentifier("flight." + id)
    }
    private var disclosure: some View {
        Group {
            if idle && !setup.paired {
                Text(L.t("Setup uses a local VPN, which may disconnect yours.", "设置会使用本地 VPN，可能会断开你现有的 VPN。"))
            } else if idle && shouldCheck {
                Text(L.t("This check uses a local VPN, which may disconnect yours.", "此检查会使用本地 VPN，可能会断开你现有的 VPN。"))
            } else if idle && !model.signedIn {
                Text(L.t("Independent app. Sign-in may say Codex.", "独立应用，登录时可能显示 Codex。"))
            } else if idle && !micDenied {
                Text(model.brain.routed ? L.t("\(RouterSetup.saved.hands.maker) gets your screen and iOS hears your voice during a call.", "通话期间 \(RouterSetup.saved.hands.maker) 会看到你的屏幕，iOS 识别你的语音。")
                    : L.t("OpenAI sees your screen and hears you during a call.", "通话期间 OpenAI 会看到你的屏幕并听到你的声音。"))
            }
        }.font(.footnote).foregroundStyle(FlightPalette.detail).lineSpacing(2).frame(maxWidth: 325)
    }

    /// The Action button or Siri. Unfinished setup just stays on screen.
    private func pressed() async {
        if live { model.stop(); return }
        afterSheet = nil
        sheet = nil
        // A page may be closing, or the last call.
        for _ in 0..<50 where !(model.phase == .idle && UIApplication.shared.applicationState == .active) {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        guard !guided, idle, page == nil, !showTest else { return }
        model.start()
    }

    private func finishSheet() {
        let action = afterSheet
        afterSheet = nil
        guard scene == .active, UIApplication.shared.isProtectedDataAvailable,
            idle, !showTest, page == nil
        else { return }
        switch action {
        case .signIn: if model.brain.routed { sheet = .router } else { model.signIn() }
        case .router: model.signIn(.mix)
        case .pair: setup.pair()
        case .guide:
            model.pairingChanged()
            completedSetup = false
        case .check: model.checkConnection()
        case .test: showTest = true
        case .forget: setup.forget()
        case nil: break
        }
    }
}
