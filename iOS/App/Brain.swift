import Foundation

/// Who runs the phone.
enum Brain: String, CaseIterable, Sendable {
    /// Skydive is one OpenAI model that listens, watches and acts. `mix` is
    /// iOS speech recognition plus a vision model from any OpenAI-compatible
    /// endpoint the owner configured, paid from their own key.
    case skydive, mix
    private static let slot = "brain"
    static var chosen: Self {
        get { UserDefaults.standard.string(forKey: slot).flatMap(Self.init) ?? .skydive }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: slot) }
    }
    var routed: Bool { self == .mix }
    /// What the app calls it in a sentence or on a button.
    var name: String { routed ? "SkyDive" : "Skydive" }
    var account: String { routed ? Self.providerName : "ChatGPT" }
    /// The current provider's name, read straight from the saved setup so
    /// this stays usable off the main actor.
    private static var providerName: String {
        guard let data = UserDefaults.standard.data(forKey: "router-setup"),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = root["savedProviders"] as? [[String: Any]], !list.isEmpty else { return "DeepSeek" }
        let current = list.first { $0["id"] as? String == root["currentProviderID"] as? String } ?? list[0]
        return current["name"] as? String ?? "DeepSeek"
    }
}
