import SwiftUI

/// Who runs the phone, and the choices that change how. Everything applies from
/// the next call.
struct YourAIPage: View {
    let brain: Brain
    let use: (Brain) -> Void
    let close: () -> Void
    @State private var setup = RouterSetup.saved

    var body: some View {
        FlightPage(title: L.key("Your AI", "你的 AI"), id: "ai.done", close: close) {
            VStack(spacing: 10) {
                Choice(title: "Skydive", note: L.key("On your ChatGPT plan", "使用你的 ChatGPT 套餐"), chosen: brain == .skydive, id: "ai.skydive") { use(.skydive) }
                Choice(title: L.key("Your own API", "你自己的 API"), note: L.key("Any OpenAI-compatible endpoint, iOS speech", "任意 OpenAI 兼容端点，iOS 语音识别"), chosen: brain == .mix, id: "ai.mix") { use(.mix) }
            }
            if brain == .mix { MixSections(setup: $setup) } else {
                Text(L.t("OpenAI hears you and sees your screen.", "OpenAI 会听到你说话并看到你的屏幕。")).modifier(SmallPrint())
            }
        }
        .onChange(of: setup) { _, next in RouterSetup.saved = next }
    }
}
struct SmallPrint: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.footnote).foregroundStyle(FlightPalette.detail).lineSpacing(2)
            .padding(.horizontal, 16).fixedSize(horizontal: false, vertical: true)
    }
}

private struct Choice: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let chosen: Bool
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(note).font(.footnote).foregroundStyle(FlightPalette.detail)
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(chosen ? FlightPalette.sea : FlightPalette.detail.opacity(0.4))
            }
            .padding(.horizontal, 18).padding(.vertical, 14).contentShape(Rectangle())
            .flightCard()
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(FlightPalette.action.opacity(chosen ? 0.6 : 0), lineWidth: 1.5))
        }
        .buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier(id)
    }
}

private struct MixSections: View {
    @Binding var setup: RouterSetup
    @State private var credit: Double?
    @State private var last = RouterTally.last

    var body: some View {
        FlightSection(footer: footer) { Tradeoff(setup: $setup).padding(18) }
        FlightSection {
            NavigationLink { ProviderPage(setup: $setup) } label: {
                FlightRow(title: L.key("API provider", "API 提供商"), note: "\(setup.provider.name) · \(setup.provider.model)", icon: "server.rack", hue: .mint) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.provider")
            NavigationLink { HandsPage(hands: $setup.hands) } label: {
                FlightRow(title: L.key("Sees and taps", "看屏幕与点按"), note: "\(setup.hands.name)", icon: "hand.tap.fill", hue: .sky) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.hands")
            NavigationLink { EarsPage(ears: $setup.ears) } label: {
                FlightRow(title: L.key("Hears you", "听你说话"), note: "\(setup.ears.name)", icon: "ear.fill", hue: .rose) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.ears")
            NavigationLink { AdvancedPage(setup: $setup) } label: {
                FlightRow(title: L.key("Advanced", "高级"), note: setup.changes == 0 ? nil : L.key("\(setup.changes) changed", "已改 \(setup.changes) 项"),
                    icon: "slider.horizontal.3", hue: .lilac) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.advanced")
        }
        FlightSection(footer: L.key("iOS hears you. \(setup.hands.maker) sees your screen.", "iOS 听你说话，\(setup.hands.maker) 看你的屏幕。")) {
            if let last {
                FlightRow(title: L.key("Last call", "上次通话"), note: "\(words(last))", icon: "clock.fill", hue: .lilac)
            }
            if setup.provider.isDeepSeek {
            Link(destination: URL(string: "https://platform.deepseek.com/usage")!) {
                FlightRow(title: L.key("DeepSeek balance", "DeepSeek 余额"), icon: "creditcard.fill", hue: .mint) {
                    HStack(spacing: 6) {
                        if let credit { Text(credit, format: .currency(code: "USD")).font(.subheadline.weight(.semibold)).monospacedDigit() }
                        RowArrow(leaves: true)
                    }
                }
            }
            .buttonStyle(RowButton())
            }
        }
        .task { credit = await RouterCatalog.credit() }
        // Picking a model by hand retargets the current provider at it.
        .onChange(of: setup.hands) { _, hands in
            guard hands.id != setup.provider.model else { return }
            var provider = setup.provider
            provider.model = hands.id
            setup.provider = provider
        }
    }
    private var footer: LocalizedStringKey? {
        if setup.hands.passed == nil { return L.key("Not tested by us.", "我们未测试过。") }
        return setup.tuning.changes > 0 ? L.key("Tested without your own settings.", "测试时未使用你的自选设置。") : nil
    }
    /// What the choices above did for its owner, in numbers only.
    private func words(_ tally: RouterTally) -> String {
        [L.t("\(tally.requests) \(tally.requests == 1 ? "request" : "requests")", "\(tally.requests) 次请求"),
         tally.each.map { ModelPrice.seconds($0) + L.t(" a step", " / 步") }, ModelPrice.words(tally.dollars * 100)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The three tested places between fast and careful, and what each one means.
private struct Tradeoff: View {
    @Binding var setup: RouterSetup
    private var place: Binding<Double> {
        Binding(get: { Double((setup.preset ?? .balanced).rawValue) }, set: { value in
            guard let preset = RouterSetup.Preset(rawValue: Int(value.rounded())), preset != setup.preset else { return }
            setup.pace = preset
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.weight(.bold)).tracking(-0.4)
            VStack(spacing: 6) {
                Slider(value: place, in: 0...2, step: 1) { Text(L.t("Speed or accuracy", "速度或准确度")) } minimumValueLabel: {
                    Image(systemName: "hare.fill")
                } maximumValueLabel: {
                    Image(systemName: "scope")
                }
                .tint(FlightPalette.sea).opacity(setup.preset == nil ? 0.45 : 1).accessibilityIdentifier("ai.tradeoff")
                .accessibilityValue(Text(title))
                HStack { Text(L.t("Faster", "更快")); Spacer(); Text(L.t("More accurate", "更准确")) }.font(.caption).foregroundStyle(FlightPalette.detail)
            }
            if setup.hands.passed != nil {
                HStack(alignment: .top, spacing: 10) {
                    Fact(value: setup.hands.pace.map(ModelPrice.seconds), label: L.key("a step", "每步用时"))
                    Fact(value: setup.hands.passed.map { L.t("\($0) of \(RouterModel.trials)", "\($0) / \(RouterModel.trials)") }, label: L.key("tests passed", "测试通过"))
                    Fact(value: setup.hands.each.map(ModelPrice.words), label: L.key("a request", "每次请求"))
                }
            }
        }
    }
    private var title: LocalizedStringKey {
        switch setup.preset {
        case .fastest: L.key("Fastest", "最快")
        case .balanced: L.key("Balanced", "均衡")
        case .careful: L.key("Most careful", "最仔细")
        case nil: L.key("Your own pick", "自选")
        }
    }
}
private struct Fact: View {
    let value: String?
    let label: LocalizedStringKey
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value ?? "–").font(.headline).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(FlightPalette.detail).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
enum ModelPrice {
    static func words(_ cents: Double) -> String {
        cents < 1 ? L.t("under 1¢", "不到 1¢") : cents < 100 ? "\(Int(cents.rounded()))¢" : (cents / 100).formatted(.currency(code: "USD"))
    }
    static func seconds(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(1)))) s" }
}
private extension RouterModel {
    var each: Double? { cents.map { $0 / 10 } }
}

private struct EarsPage: View {
    @Binding var ears: RouterSetup.Ears
    var body: some View {
        ChoicePage(title: L.key("Hears you", "听你说话")) {
            FlightSection(footer: L.key("Both understand many languages.", "两种都能理解多种语言。"), inset: 18) {
                ForEach(RouterSetup.Ears.allCases) { option in
                    Pick(title: "\(option.name)", note: option.foresees ? L.key("Can tell when you’re about to finish", "能判断你快说完了") : L.key("Waits until you’ve finished", "等你说完再处理"),
                        chosen: option == ears) { ears = option }
                }
            }
        }
    }
}

private struct HandsPage: View {
    @Binding var hands: RouterModel
    @State private var others = [RouterModel]()
    @State private var failed = false
    @State private var query = ""
    private var found: [RouterModel] {
        let words = query.trimmingCharacters(in: .whitespaces)
        let known = Set(RouterModel.tested.map(\.id))
        return others.filter { !known.contains($0.id) && (words.isEmpty || $0.name.localizedStandardContains(words) || $0.maker.localizedStandardContains(words)) }
    }
    var body: some View {
        ChoicePage(title: L.key("Sees and taps", "看屏幕与点按")) {
            if query.isEmpty {
                FlightSection(title: L.key("Tested on an iPhone screen", "已在 iPhone 屏幕上测试"), footer: L.key("Time a step, tests passed, cost a request.", "每步用时、测试通过数、每次请求费用。"), inset: 18) {
                    ForEach(RouterModel.tested) { model in row(model) }
                }
            }
            if !RouterModel.tested.contains(where: { $0.id == hands.id }), query.isEmpty {
                FlightSection(title: L.key("Your pick", "你的选择"), inset: 18) { row(hands) }
            }
            FlightSection(title: L.key("Models", "模型"), footer: L.key("Pick a provider under API provider; the model must support image input and tool calls.", "在 API 提供商中选择提供商；模型必须支持图片输入和工具调用。"), inset: 18) {
                if found.isEmpty {
                    Text(failed ? L.t("Couldn’t load the list. Check your connection.", "无法加载列表，请检查网络连接。") : others.isEmpty ? L.t("Loading…", "加载中…") : L.t("No match.", "无匹配结果。"))
                        .font(.subheadline).foregroundStyle(FlightPalette.detail).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(found.prefix(query.isEmpty ? 12 : 40)) { model in row(model) }
                }
            }
        }
        .searchable(text: $query, prompt: L.t("Search models", "搜索模型"))
        .task {
            guard others.isEmpty else { return }
            do { others = try await RouterCatalog.models(); failed = others.isEmpty } catch { failed = true }
        }
    }
    private func row(_ model: RouterModel) -> some View {
        Pick(title: "\(model.name)", note: "\(facts(model))", chosen: model.id == hands.id) { hands = model }
    }
    private func facts(_ model: RouterModel) -> String {
        [model.maker, model.pace.map(ModelPrice.seconds),
         model.passed.map { L.t("\($0) of \(RouterModel.trials)", "\($0) / \(RouterModel.trials)") },
         model.each.map { (model.pace == nil && $0 >= 1 ? L.t("about ", "约 ") : "") + ModelPrice.words($0) }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// A second level inside the sheet, with the same sky and cards.
struct ChoicePage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content }
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 28)
        }
        .background { FlightSky(calm: true) }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
private struct Pick: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let chosen: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium))
                    Text(note).font(.footnote).foregroundStyle(FlightPalette.detail)
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if chosen { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(FlightPalette.sea) }
            }
            .padding(.horizontal, 18).padding(.vertical, 13).contentShape(Rectangle())
        }
        .buttonStyle(RowButton()).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
