import Foundation

/// A model that looks at the screen and picks the steps.
struct RouterModel: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var maker: String
    /// Claude and GPT count in pixels of the picture, others in thousandths.
    var pixels: Bool
    /// GPT sends one step at a time, so its tap can carry the next ones along.
    var chains: Bool?
    /// OpenRouter's `reasoning` setting as JSON. Thinking first costs time on every step.
    var reasoning: String?
    /// More request settings as JSON, such as a faster service tier.
    var extra: String?
    /// Our own test, if it took part: seconds to choose a step, requests done
    /// right out of `trials`, and what ten requests cost in US cents.
    var pace: Double?
    var passed: Int?
    var cents: Double?

    /// One the owner named that isn't in OpenRouter's list.
    static func named(_ id: String) -> Self {
        let parts = id.split(separator: "/", maxSplits: 1).map(String.init)
        return Self(id: id, name: parts.last ?? id, maker: parts.count > 1 ? parts[0].capitalized : "OpenRouter",
                    pixels: counted(id), chains: id.hasPrefix("openai/") ? true : nil)
    }
    static func counted(_ id: String) -> Bool { ["anthropic/", "openai/"].contains { id.hasPrefix($0) } }
}

/// The owner's own request settings, on top of whichever model is chosen.
/// Nil keeps ours.
struct RouterTuning: Codable, Equatable, Sendable {
    enum Thinking: String, Codable, CaseIterable, Identifiable, Sendable {
        case off, minimal, low, medium, high
        var id: String { rawValue }
    }
    var thinking: Thinking?
    /// The longest side of the picture. Bigger is easier to read and slower.
    var side: Int?
    /// Whether taps count in pixels of the picture or in thousandths of it.
    var pixels: Bool?
    var temperature: Double?
    /// Added to the instructions, and JSON added to every request.
    var words: String?
    var json: String?

    /// The phone's keyboard likes to write curly quotes.
    static func object(_ json: String?) -> [String: Any]? {
        guard let json else { return nil }
        let plain = json.replacingOccurrences(of: "[\u{201C}\u{201D}]", with: "\"", options: .regularExpression)
        return try? JSONSerialization.jsonObject(with: Data(plain.utf8)) as? [String: Any]
    }
    var changes: Int {
        [thinking != nil, side != nil, pixels != nil, temperature != nil, words?.isEmpty == false, Self.object(json)?.isEmpty == false].count { $0 }
    }
}

/// What listens, what acts and how eager both are.
struct RouterSetup: Codable, Equatable, Sendable {
    enum Ears: String, Codable, CaseIterable, Identifiable, Sendable {
        case scribe3 = "elevenlabs/scribe-v3-live", scribe2 = "elevenlabs/scribe-v2-realtime"
        var id: String { rawValue }
        var name: String { L.t("iOS speech recognition", "iOS 语音识别") }
        /// v3 also says how likely it is that the owner has finished.
        var foresees: Bool { self == .scribe3 }
    }
    var hands: RouterModel
    /// Saved OpenAI-compatible endpoints and which one is in use. Optional
    /// so a setup saved before providers existed still opens; it then reads
    /// as the DeepSeek preset, keeping its saved key.
    private var savedProviders: [APIProvider]?
    private var currentProviderID: String?
    var providers: [APIProvider] {
        get { savedProviders ?? [.deepseek] }
        set { savedProviders = newValue }
    }
    var provider: APIProvider {
        get { providers.first { $0.id == currentProviderID } ?? providers.first ?? .deepseek }
        set {
            if let at = providers.firstIndex(where: { $0.id == newValue.id }) { providers[at] = newValue }
            else { providers.append(newValue) }
            currentProviderID = newValue.id
            hands = newValue.isDeepSeek && newValue.model == APIProvider.deepseek.model
                ? RouterModel.tested[0]
                : RouterModel(id: newValue.model, name: newValue.model, maker: newValue.name,
                              pixels: RouterModel.counted(newValue.model),
                              chains: newValue.model.hasPrefix("openai/") || newValue.kind == .openai ? true : nil)
        }
    }
    /// Speed/accuracy place. One DeepSeek model serves all three, so the
    /// place is stored itself instead of being read off the model.
    var pace: Preset?
    var ears = Ears.scribe3
    /// Think as soon as the owner seems to have finished, and open a named app
    /// while they are still talking.
    var eager = false
    /// Do "Open Maps" or "Go home" without a model.
    var instant = true
    /// Optional, so a setup saved by an earlier build still opens.
    private var tuned: RouterTuning?
    var tuning: RouterTuning {
        get { tuned ?? RouterTuning() }
        set { tuned = newValue == RouterTuning() ? nil : newValue }
    }
    init(hands: RouterModel) { self.hands = hands }
    /// How many of the settings under Advanced its owner has changed.
    var changes: Int { tuning.changes + (eager ? 1 : 0) + (instant ? 0 : 1) }

    /// Everything in a request but its words, picture and tools.
    func options(for hands: RouterModel) -> [String: Any] {
        var body: [String: Any] = [
            "model": provider.model, "stream": true, "max_tokens": 2048, "tool_choice": "auto",
        ]
        // Kimi / Moonshot (MiniSkydive #93): fixed-temperature models reject any other
        // value and take a top-level reasoning_effort instead of chat_template_kwargs.
        if provider.isKimi { body["reasoning_effort"] = "low" } else { body["temperature"] = tuning.temperature ?? 0 }
        // DeepSeek-only switch; other services reject unknown fields.
        if provider.isDeepSeek { body["thinking"] = ["type": "disabled"] }
        func add(_ json: String?) {
            for (key, value) in RouterTuning.object(json) ?? [:] where !["messages", "tools", "stream"].contains(key) {
                // Naming a provider shouldn't lose the rest of our rules for them.
                if key == "provider", let old = body[key] as? [String: Any], let new = value as? [String: Any] { body[key] = old.merging(new) { $1 } } else { body[key] = value }
            }
        }
        add(tuning.json)
        if provider.isKimi { body.removeValue(forKey: "temperature") }
        body["model"] = provider.model
        body.removeValue(forKey: "provider")
        body.removeValue(forKey: "reasoning")
        body.removeValue(forKey: "usage")
        return body
    }

    private static let slot = "router-setup"
    @MainActor private static var kept: Self?
    @MainActor static var saved: Self {
        get {
            if let kept { return kept }
            let read = UserDefaults.standard.data(forKey: slot).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }.map { setup in
                // Tested models keep the settings this version of the app ships.
                var setup = setup
                if let known = RouterModel.tested.first(where: { $0.id == setup.hands.id }) { setup.hands = known }
                // Build 37 turns off eager start once for existing installs: partial
                // speech ("微") must never open an app or start a task by itself.
                if !UserDefaults.standard.bool(forKey: "router-eager-off-v37") {
                    setup.eager = false
                    UserDefaults.standard.set(true, forKey: "router-eager-off-v37")
                    UserDefaults.standard.set(try? JSONEncoder().encode(setup), forKey: slot)
                }
                return setup
            } ?? Self(hands: Preset.balanced.model)
            kept = read
            return read
        }
        set {
            kept = newValue
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: slot)
        }
    }

    /// Three places between fast and careful.
    enum Preset: Int, CaseIterable, Identifiable, Codable, Sendable {
        case fastest, balanced, careful
        var id: Int { rawValue }
    }
    var preset: Preset? { pace ?? .fastest }
    /// Longest side of the screenshot sent to the model: smaller is
    /// faster, bigger is easier to read. Advanced tuning still wins.
    var pictureSide: Int { tuning.side ?? [768, 1024, 1280][(preset ?? .fastest).rawValue] }
}

/// The last call, in numbers only. Shown to its owner, kept on this phone.
struct RouterTally: Codable, Equatable, Sendable {
    var model: String
    var ended = Date()
    var requests = 0, steps = 0
    /// From the end of the owner's voice to the first step, and from step to step.
    var first: Double?
    var each: Double?
    var dollars = 0.0

    private static let slot = "router-tally"
    static var last: Self? {
        get { UserDefaults.standard.data(forKey: slot).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: slot) }
    }
    static func middle(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }
}

/// Any OpenAI-compatible endpoint. DeepSeek reports a balance; the rest
/// are checked by listing their models.
enum RouterCatalog {
    static func models() async throws -> [RouterModel] { RouterModel.tested }
    /// Only models that can see a picture and answer with steps.
    static func read(_ data: Data) -> [RouterModel] {
        let all = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return all.compactMap { entry in
            guard let id = entry["id"] as? String, !id.contains(":"), !id.hasPrefix("~"), !id.hasPrefix("openrouter/"),
                  let shape = entry["architecture"] as? [String: Any],
                  (shape["input_modalities"] as? [String])?.contains("image") == true, (shape["output_modalities"] as? [String])?.contains("text") == true,
                  (entry["supported_parameters"] as? [String])?.contains("tools") == true else { return nil }
            if let known = RouterModel.tested.first(where: { $0.id == id }) { return known }
            let full = entry["name"] as? String ?? id, parts = full.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let price = entry["pricing"] as? [String: Any]
            func cost(_ key: String) -> Double { Double(price?[key] as? String ?? "") ?? 0 }
            let thought = entry["reasoning"] as? [String: Any], efforts = thought?["supported_efforts"] as? [String] ?? []
            let calm = thought == nil ? nil : thought?["mandatory"] as? Bool == true
                ? ["minimal", "low", "medium"].first(where: efforts.contains).map { "{\"effort\":\"\($0)\"}" } : #"{"enabled":false}"#
            // About seven steps a request, 3,000 tokens in and 70 out each.
            let cents = 10 * 7 * (3000 * cost("prompt") + 70 * cost("completion")) * 100
            return RouterModel(id: id, name: parts.last ?? id, maker: parts.count > 1 ? parts[0] : id.split(separator: "/").first.map { $0.capitalized } ?? "",
                               pixels: RouterModel.counted(id), chains: id.hasPrefix("openai/") ? true : nil, reasoning: calm, cents: cents > 0 ? cents : nil)
        }
    }
    /// A model by its full name on OpenRouter. The part after a colon, such as
    /// `:nitro`, picks how it runs, and the list leaves it out.
    static func find(_ id: String, in list: [RouterModel]) -> RouterModel? {
        let plain = id.split(separator: ":").first.map(String.init) ?? id
        guard var found = list.first(where: { $0.id == plain }) else { return nil }
        if plain != id { found = RouterModel(id: id, name: "\(found.name) (\(id.dropFirst(plain.count + 1)))", maker: found.maker, pixels: found.pixels, chains: found.chains, reasoning: found.reasoning) }
        return found
    }
    /// What is left on the key, in dollars. Only DeepSeek says; nil else.
    @MainActor static func credit() async -> Double? {
        let provider = RouterSetup.saved.provider
        guard provider.isDeepSeek, let key = RouterVault.read() else { return nil }
        guard let url = provider.balanceURL,
              let (data, response) = try? await about(key, url: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let infos = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["balance_infos"] as? [[String: Any]]
        else { return nil }
        return infos.compactMap { Double($0["total_balance"] as? String ?? "") }.first
    }
    static func accepts(_ key: String, provider: APIProvider) async throws -> Bool {
        if (try await about(key, provider: provider).1 as? HTTPURLResponse)?.statusCode == 200 { return true }
        guard provider.isDeepSeek, let url = provider.balanceURL else { return false }
        return (try await about(key, url: url).1 as? HTTPURLResponse)?.statusCode == 200
    }
    /// Test the connection and fetch model ids in one GET {base}/models.
    /// Throws GlideError with status/server message; never logs the key.
    static func fetchModels(_ key: String, provider: APIProvider) async throws -> [String] {
        guard let url = provider.modelsURL, !provider.root.isEmpty else {
            throw GlideError.account(L.t("That base URL isn’t a web address.", "该基础 URL 不是有效的网址。"))
        }
        let (data, response) = try await about(key, url: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let detail = serverMessage(data)
            let base = L.t("\(provider.name) answered HTTP \(status).", "\(provider.name) 返回 HTTP \(status)。")
            throw GlideError.account(detail.isEmpty ? base : base + " " + detail)
        }
        return parseModelIDs(data)
    }
    /// data[].id (OpenAI/JetHub/OpenRouter/DeepSeek); also tolerates
    /// data as plain strings and a top-level models array.
    static func parseModelIDs(_ data: Data) -> [String] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        var ids: [String] = []
        for key in ["data", "models"] {
            if let rows = root[key] as? [[String: Any]] {
                ids += rows.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
            } else if let rows = root[key] as? [String] {
                ids += rows
            }
        }
        var seen = Set<String>()
        return ids.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
    private static func serverMessage(_ data: Data) -> String {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return "" }
        if let error = root["error"] as? [String: Any], let message = error["message"] as? String { return message }
        if let message = root["error"] as? String { return message }
        if let message = root["message"] as? String { return message }
        return ""
    }
    private static func about(_ key: String, provider: APIProvider) async throws -> (Data, URLResponse) {
        guard let url = provider.checkURL else { throw GlideError.account(L.t("That base URL isn’t a web address.", "该基础 URL 不是有效的网址。")) }
        return try await about(key, url: url)
    }
    private static func about(_ key: String, url: URL) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        return try await URLSession(configuration: .ephemeral).data(for: request)
    }
}
