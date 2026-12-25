import SwiftUI

/// Any model by name, and the settings sent with it. Everything left alone
/// stays the way we tested it.
struct AdvancedPage: View {
    @Binding var setup: RouterSetup

    var body: some View {
        ChoicePage(title: L.key("Advanced", "高级")) {
            OwnModel(setup: $setup)
            FlightSection(title: L.key("Settings", "设置"), inset: 18) {
                Option(title: L.key("Thinking", "思考"), choice: $setup.tuning.thinking, choices: [(.off, L.t("Off", "关"))] + [
                    (.minimal, L.t("Minimal", "最少")), (.low, L.t("Low", "低")), (.medium, L.t("Medium", "中")), (.high, L.t("High", "高"))])
                Option(title: L.key("Picture size", "图片大小"), choice: $setup.tuning.side, choices: [(768, L.t("Small", "小")), (1024, L.t("Medium", "中")), (1536, L.t("Large", "大"))])
                Option(title: L.key("Tap positions", "点按坐标"), choice: $setup.tuning.pixels, choices: [(true, L.t("Pixels", "像素")), (false, L.t("Thousandths", "千分比"))])
                Option(title: L.key("Temperature", "温度"), choice: $setup.tuning.temperature, choices: [0, 0.3, 0.7, 1].map { ($0, $0.formatted()) })
            }
            FlightSection(title: L.key("Timing", "时机")) {
                Switch(title: L.key("Start before I finish", "说完前先开始"), note: L.key("Opens apps as you name them", "你一说出应用名就打开"), icon: "bolt.fill", hue: .lilac, on: $setup.eager)
                Switch(title: L.key("Instant commands", "即时指令"), note: L.key("Such as “Open Maps”, in English", "如英文的“Open Maps”"), icon: "forward.fill", hue: .sky, on: $setup.instant)
            }
            FlightSection(title: L.key("Extra instructions", "额外指令")) {
                Words(text: $setup.tuning.words.words, prompt: L.t("Always use metric units.", "始终使用公制单位。"), id: "ai.words")
            }
            FlightSection(title: L.key("Request JSON", "请求 JSON"), footer: trouble) {
                Words(text: $setup.tuning.json.words, prompt: #"{"top_p": 0.9}"#, code: true, id: "ai.json")
            }
            if setup.changes > 0 {
                Button(L.t("Reset settings", "重置设置")) {
                    withAnimation { setup.tuning = .init(); setup.eager = false; setup.instant = true }
                }
                .buttonStyle(FlightButton(.quiet)).accessibilityIdentifier("ai.reset")
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }
    private var trouble: LocalizedStringKey? {
        let json = setup.tuning.json?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return json.isEmpty || RouterTuning.object(json) != nil ? nil : L.key("Not valid JSON yet, so it’s left out.", "还不是有效的 JSON，已将其忽略。")
    }
}

private extension Optional where Wrapped == String {
    /// A text field needs words, and none of them means nothing was set.
    var words: String {
        get { self ?? "" }
        set { self = newValue.isEmpty ? nil : newValue }
    }
}

private struct OwnModel: View {
    @Binding var setup: RouterSetup
    @State private var name = ""
    @State private var state = Note.none
    @State private var work: Task<Void, Never>?
    @FocusState private var writing: Bool
    private enum Note: Equatable { case none, looking, testing, unknown, said(LocalizedStringKey, good: Bool) }
    private var typed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var fresh: Bool { !typed.isEmpty && typed != setup.hands.id }

    var body: some View {
        FlightSection(title: L.key("Model", "模型"), footer: L.key("It has to see pictures and use tools.", "它必须能看图片并使用工具。"), inset: 18) {
            HStack(spacing: 10) {
                TextField("maker/model", text: $name).font(.body.monospaced()).focused($writing)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).submitLabel(.done)
                    .onSubmit { if fresh { look() } }
                    .accessibilityLabel(L.t("Model name", "模型名称")).accessibilityIdentifier("ai.model")
                if fresh {
                    Button(L.t("Use", "使用"), action: look).font(.body.weight(.semibold)).foregroundStyle(FlightPalette.action)
                        .disabled(state == .looking).accessibilityIdentifier("ai.model.use")
                }
            }
            .padding(.horizontal, 18).frame(minHeight: 58)
            HStack(spacing: 10) {
                note.font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if state == .looking || state == .testing { ProgressView() }
                else if state == .unknown { action(L.key("Use anyway", "仍要使用")) { take(.named(typed)) } }
                else if !fresh { action(L.key("Test", "测试"), test).accessibilityIdentifier("ai.model.test") }
            }
            .padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 58)
        }
        .onAppear { name = setup.hands.id }
        .onDisappear { work?.cancel() }
        .onChange(of: name) { if state != .looking { state = .none } }
    }
    private func action(_ title: LocalizedStringKey, _ run: @escaping () -> Void) -> some View {
        Button(title, action: run).font(.body.weight(.semibold)).foregroundStyle(FlightPalette.action).frame(minHeight: 44)
    }
    private var note: Text {
        switch state {
        case .looking: Text(L.t("Looking it up…", "正在查找…")).foregroundStyle(FlightPalette.detail)
        case .testing: Text(L.t("Asking for one tap…", "正在请求一次点按…")).foregroundStyle(FlightPalette.detail)
        case .unknown: Text(L.t("Not a known model. Type the exact model name your provider uses.", "不是已知模型。请输入提供商使用的确切模型名称。")).foregroundStyle(FlightPalette.detail)
        case .said(let words, let good): Text(words).foregroundStyle(good ? FlightPalette.sea : FlightPalette.ink)
        case .none: Text(fresh ? L.t("Not in use yet", "尚未使用") : L.t("In use: \(setup.hands.name)", "使用中：\(setup.hands.name)")).foregroundStyle(FlightPalette.detail)
        }
    }
    private func look() {
        writing = false
        state = .looking
        let wanted = typed
        work = Task {
            do {
                let list = try await RouterCatalog.models()
                guard !Task.isCancelled, wanted == typed else { state = .none; return }
                if let found = RouterCatalog.find(wanted, in: list) { take(found) } else { state = .unknown }
            } catch { state = .said(L.key("Couldn’t reach the provider. Try again.", "无法连接提供商，请重试。"), good: false) }
        }
    }
    private func take(_ model: RouterModel) {
        setup.hands = model
        name = model.id
        state = .none
    }
    private func test() {
        writing = false
        state = .testing
        work = Task {
            let outcome = await RouterProbe.run(setup)
            guard !Task.isCancelled else { return }
            switch outcome {
            case .hit(let seconds): state = .said(L.key("Hit the target in \(ModelPrice.seconds(seconds)).", "在 \(ModelPrice.seconds(seconds)) 内点中了目标。"), good: true)
            case .turned(let pixels):
                setup.tuning.pixels = pixels
                let counting: String = pixels ? L.t("pixels", "像素") : L.t("thousandths", "千分比")
                state = .said(L.key("Hit the target counting in \(counting), so taps now do too.", "以\(counting)计数点中了目标，点按也改为这种计数。"), good: true)
            case .missed: state = .said(L.key("Missed the target. It may not suit this.", "没点中目标，它可能不适合这个用途。"), good: false)
            case .failed(let why): state = .said(LocalizedStringKey(why), good: false)
            }
        }
    }
}

/// A setting that is ours until its owner picks another.
private struct Option<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var choice: Value?
    let choices: [(value: Value, name: String)]
    var body: some View {
        HStack {
            Text(title).font(.body.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            Picker(title, selection: $choice) {
                Text(L.t("Automatic", "自动")).tag(Value?.none)
                ForEach(choices, id: \.value) { Text($0.name).tag(Value?.some($0.value)) }
            }
            .labelsHidden().pickerStyle(.menu).tint(choice == nil ? FlightPalette.detail : FlightPalette.action)
        }
        .padding(.leading, 18).padding(.trailing, 8).frame(minHeight: 54)
    }
}

private struct Words: View {
    @Binding var text: String
    let prompt: String
    var code = false
    let id: String
    var body: some View {
        TextField(prompt, text: $text, axis: .vertical).lineLimit(2...8)
            .font(code ? .callout.monospaced() : .body)
            .textInputAutocapitalization(code ? .never : .sentences).autocorrectionDisabled(code)
            .keyboardType(code ? .asciiCapable : .default)
            .padding(.horizontal, 18).padding(.vertical, 14).accessibilityIdentifier(id)
    }
}
