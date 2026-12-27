import Foundation

/// One OpenAI-compatible endpoint the owner can point SkyDive at: a base
/// URL, a model name, and (in the Keychain, not here) its key. DeepSeek is
/// only the default preset, not a requirement. The model must accept image
/// input and tool calls, or it cannot drive the phone.
struct APIProvider: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case deepseek, openai, openrouter, custom
        var id: String { rawValue }
        var label: String {
            switch self {
            case .deepseek: "DeepSeek"
            case .openai: "OpenAI"
            case .openrouter: "OpenRouter"
            case .custom: L.t("Custom", "自定义")
            }
        }
    }
    var id: String
    var kind: Kind
    var name: String
    var baseURL: String
    var model: String

    /// DeepSeek keeps the id (and Keychain slot) it always had, so an
    /// existing saved key becomes this preset's key with no migration step.
    static let deepseek = APIProvider(id: "deepseek", kind: .deepseek, name: "DeepSeek",
                                      baseURL: "https://api.deepseek.com", model: "deepseek-flash")
    static let openai = APIProvider(id: "openai", kind: .openai, name: "OpenAI",
                                    baseURL: "https://api.openai.com/v1", model: "")
    static let openrouter = APIProvider(id: "openrouter", kind: .openrouter, name: "OpenRouter",
                                        baseURL: "https://openrouter.ai/api/v1", model: "")
    static func custom() -> APIProvider {
        APIProvider(id: "custom-" + UUID().uuidString, kind: .custom, name: L.t("Custom", "自定义"), baseURL: "", model: "")
    }
    static let presets = [deepseek, openai, openrouter]

    var isDeepSeek: Bool { kind == .deepseek }
    /// Kimi / Moonshot endpoints ignore chat_template_kwargs and some models reject
    /// any temperature other than 1; they take a top-level reasoning_effort instead.
    var isKimi: Bool {
        let host = (URL(string: root)?.host ?? "").lowercased()
        let known = ["api.kimi.com", "api.kimi.ai", "api.moonshot.cn", "api.moonshot.ai"]
        return known.contains(host) || host.contains("kimi") || host.contains("moonshot")
    }
    /// Base with no trailing slash, so paths can be appended plainly.
    /// A base may already end in /v1 (OpenAI, OpenRouter) or not (DeepSeek).
    var root: String {
        var text = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }
    func url(_ path: String) -> URL? { URL(string: root + path) }
    var chatURL: URL? { url("/chat/completions") }
    /// Model list: every OpenAI-compatible gateway (JetHub included)
    /// answers GET {base}/models with data[].id.
    var modelsURL: URL? { url("/models") }
    var balanceURL: URL? { url("/user/balance") }
    /// Where a key is checked: models first for everyone; DeepSeek can
    /// fall back to its balance report.
    var checkURL: URL? { modelsURL }
    var ready: Bool { chatURL != nil && !root.isEmpty && !model.trimmingCharacters(in: .whitespaces).isEmpty }
}
