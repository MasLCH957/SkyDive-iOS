import SwiftUI
import UIKit

/// Pick or edit the OpenAI-compatible endpoint that sees the screen.
/// The model must accept image input and tool calls, or it cannot drive
/// the phone. Keys live in the Keychain, one slot per provider.
struct ProviderPage: View {
    @Binding var setup: RouterSetup
    @State private var draft = RouterSetup.saved.provider
    @State private var note: String?
    @State private var good = false
    @State private var testing = false
    @State private var models: [String] = []
    @State private var modelSearch = ""

    var body: some View {
        ChoicePage(title: L.key("API provider", "API 提供商")) {
            FlightSection(title: L.key("Saved", "已保存"), footer: L.key("The model must support image input and tool calls.", "模型必须支持图片输入和工具调用。"), inset: 18) {
                ForEach(setup.providers) { provider in
                    Button { pick(provider) } label: {
                        FlightRow(title: "\(provider.name)",
                                  note: "\(provider.model.isEmpty ? provider.baseURL : provider.model)",
                                  icon: "server.rack", hue: .sky) {
                            if provider.id == setup.provider.id {
                                Image(systemName: "checkmark").font(.body.weight(.semibold))
                                    .foregroundStyle(FlightPalette.sea)
                            }
                        }
                    }
                    .buttonStyle(RowButton()).accessibilityIdentifier("ai.provider.\(provider.id)")
                }
            }
            FlightSection(title: L.key("Add a preset", "添加预设"), inset: 18) {
                ForEach(APIProvider.presets.filter { preset in !setup.providers.contains { $0.id == preset.id } }) { preset in
                    Button { pick(preset) } label: {
                        FlightRow(title: "\(preset.name)", note: "\(preset.baseURL)", icon: "plus.circle.fill", hue: .mint)
                    }
                    .buttonStyle(RowButton())
                }
                Button { pick(.custom()) } label: {
                    FlightRow(title: L.key("Custom", "自定义"), note: L.key("Any OpenAI-compatible base URL", "任意 OpenAI 兼容基础 URL"), icon: "plus.circle.fill", hue: .lilac)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("ai.provider.custom")
            }
            FlightSection(title: L.key("Endpoint", "端点"), footer: L.key("Base URL may end in /v1 or not. Model is the exact name your provider uses.", "基础 URL 可以以 /v1 结尾，也可以不。模型填提供商使用的确切名称。"), inset: 18) {
                field(L.key("Name", "名称"), text: $draft.name)
                field(L.key("Base URL", "基础 URL"), text: $draft.baseURL)
                field(L.key("Model", "模型"), text: $draft.model)
            }
            if !models.isEmpty {
                FlightSection(title: L.key("Models from \(draft.name)", "\(draft.name) 的模型"), footer: L.key("Pick one, or type a model name above. It must support image input and tool calls.", "点选一个，或在上方手动输入模型名。模型必须支持图片输入和工具调用。"), inset: 18) {
                    field(L.key("Search", "搜索"), text: $modelSearch)
                    ForEach(filteredModels, id: \.self) { id in
                        Button { draft.model = id } label: {
                            FlightRow(title: "\(id)", icon: "cpu", hue: .sky) {
                                if id == draft.model {
                                    Image(systemName: "checkmark").font(.body.weight(.semibold))
                                        .foregroundStyle(FlightPalette.sea)
                                }
                            }
                        }
                        .buttonStyle(RowButton()).accessibilityIdentifier("ai.provider.model.\(id)")
                    }
                    if filteredModels.isEmpty {
                        Text(L.t("No model matches “\(modelSearch)”.", "没有模型匹配“\(modelSearch)”。"))
                            .font(.footnote).foregroundStyle(FlightPalette.detail)
                            .padding(.horizontal, 18).padding(.vertical, 10)
                    }
                }
            }
            FlightSection(footer: L.key("Copy your API key first, then paste it here. It is stored in this phone’s Keychain.", "先复制 API 密钥，再粘贴到这里。密钥保存在这台手机的钥匙串中。"), inset: 18) {
                Button { paste() } label: {
                    FlightRow(title: L.key("Paste API key", "粘贴 API 密钥"),
                              note: RouterVault.saved(draft) ? L.key("A key is saved for \(draft.name)", "已为 \(draft.name) 保存密钥") : L.key("No key saved yet", "尚未保存密钥"),
                              icon: "key.fill", hue: .rose)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("ai.provider.key")
                Button { test() } label: {
                    FlightRow(title: testing ? L.key("Testing…", "测试中…") : L.key("Test connection", "测试连接"),
                              note: L.key("Tests the key and fetches the model list", "验证密钥并获取模型列表"), icon: "antenna.radiowaves.left.and.right", hue: .sky)
                }
                .buttonStyle(RowButton()).disabled(testing).accessibilityIdentifier("ai.provider.test")
                if setup.providers.count > 1, setup.providers.contains(where: { $0.id == draft.id }) {
                    Button(role: .destructive) { remove() } label: {
                        FlightRow(title: L.key("Remove \(draft.name)", "移除 \(draft.name)"), icon: "trash.fill", hue: .rose)
                    }
                    .buttonStyle(RowButton())
                }
            }
            if let note {
                Text(note).font(.subheadline.weight(.medium))
                    .foregroundStyle(good ? FlightPalette.sea : FlightPalette.ink)
                    .padding(.horizontal, 16).accessibilityIdentifier("ai.provider.note")
            }
            Button(L.t("Save & use \(draft.name)", "保存并使用 \(draft.name)")) { save() }
                .buttonStyle(FlightButton()).disabled(!draft.ready)
                .accessibilityIdentifier("ai.provider.save")
        }
    }
    private func field(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.body.weight(.medium)).frame(width: 86, alignment: .leading)
            TextField(title, text: text)
                .font(.body.monospaced()).autocorrectionDisabled()
                .textInputAutocapitalization(.never).keyboardType(.URL)
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
    }
    private var filteredModels: [String] {
        let query = modelSearch.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return models }
        return models.filter { $0.localizedCaseInsensitiveContains(query) }
    }
    private func pick(_ provider: APIProvider) {
        draft = provider
        note = nil
        models = []
        modelSearch = ""
    }
    private func save() {
        var next = setup
        next.provider = draft
        setup = next
        note = L.t("\(draft.name) is now in use.", "现已使用 \(draft.name)。")
        good = true
    }
    private func paste() {
        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty, !key.contains(where: { $0.isWhitespace }) else {
            note = L.t("Copy your API key first, then tap Paste.", "请先复制 API 密钥，再点按粘贴。")
            good = false
            return
        }
        save()
        do {
            try RouterVault.write(key, for: draft)
            note = L.t("Key saved for \(draft.name).", "已为 \(draft.name) 保存密钥。")
            good = true
        } catch {
            note = (error as? GlideError)?.message ?? L.t("Couldn’t save the key.", "无法保存密钥。")
            good = false
        }
    }
    private func test() {
        guard !draft.root.isEmpty, draft.modelsURL != nil else {
            note = L.t("Fill in the base URL first.", "请先填写基础 URL。")
            good = false
            return
        }
        guard let key = RouterVault.read(draft) else {
            note = L.t("Paste a key for \(draft.name) first.", "请先为 \(draft.name) 粘贴密钥。")
            good = false
            return
        }
        testing = true
        note = nil
        let target = draft
        Task {
            do {
                let found = try await RouterCatalog.fetchModels(key, provider: target)
                models = found
                if found.isEmpty {
                    note = L.t("Connected, but \(target.name) listed no models. Type the model name manually above; it must support image input and tool calls.", "连接成功，但 \(target.name) 没有返回模型列表。请在上方手动输入模型名；模型必须支持图片输入和工具调用。")
                    good = false
                } else {
                    note = L.t("Connected. \(found.count) models found — pick one below.", "连接成功，找到 \(found.count) 个模型，请在下方点选。")
                    good = true
                }
            } catch {
                models = []
                if let glide = error as? GlideError {
                    note = glide.message + " " + L.t("You can still type the model name manually.", "你仍可手动输入模型名。")
                } else {
                    note = L.t("Couldn’t reach \(target.name): \(error.localizedDescription) Check the base URL and your connection, or type the model name manually.", "无法连接 \(target.name)：\(error.localizedDescription) 请检查基础 URL 和网络连接，或手动输入模型名。")
                }
                good = false
            }
            testing = false
        }
    }
    private func remove() {
        try? RouterVault.clear(draft)
        var next = setup
        next.providers.removeAll { $0.id == draft.id }
        if next.provider.id == draft.id, let first = next.providers.first { next.provider = first }
        setup = next
        draft = next.provider
        note = L.t("Removed.", "已移除。")
        good = true
    }
}
