import Foundation

/// iOS interprets physical key positions using the active hardware layout.
/// Only the owner selects a layout. Commands always carry text, never HID usages.
struct TypingLayout: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let keys: [String: [UInt16]]

    static let preference = "flight.keyboardLayout"
    static let defaultID = "en-t-k0-osx"
    static let screen = Self(id: "screen", name: "On-screen keyboard", keys: [:])
    static let layouts: [Self] = {
        guard let file = Bundle.main.url(forResource: "KeyboardLayouts", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let maps = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return maps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    static func selected(_ id: String) -> Self {
        layouts.first { $0.id == id } ?? screen
    }
    static var current: Self {
        selected(UserDefaults.standard.string(forKey: preference) ?? defaultID)
    }

    /// Keep a dead key and its base letter together. Never type a partial match.
    func strokes(for text: String) -> [UInt16]? {
        var result = [UInt16]()
        for scalar in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            guard let sequence = keys[String(scalar)] else { return nil }
            result += sequence
        }
        return result.isEmpty ? nil : result
    }

    var instructions: String {
        let fallback = "Tap the visible keyboard keys and conversion candidates. Check the result before submitting. If the keyboard is hidden, ask the owner to show it."
        if id == Self.screen.id { return "For text entry, use only the on-screen keyboard. " + fallback }
        return "The selected hardware layout is \(name). If typing fails or needs an input method, use the on-screen keyboard. " + fallback
    }
}
