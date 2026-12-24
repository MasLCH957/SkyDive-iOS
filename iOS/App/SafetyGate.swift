import Combine
import Foundation

/// Code-level safety gates, independent of what the model decides.
///
/// Two pieces: `SensitiveGate` spots banking / payment / password screens by
/// name so the call can stop before touching them, and `TakeoverGate` is the
/// hand-the-phone-back state machine that pause is not. Neither is wired
/// into RouterCall / GeminiLive yet; the call sites are listed in the
/// handoff report. Defaults are conservative in the other direction: the
/// sensitive gate ships off, so existing behaviour does not change until
/// the owner turns it on in Settings.

// MARK: Sensitive-app gate

/// Keyword gate over app names and screen text. Off by default
/// (`flight.sensitiveGate`); when on, a hit means "pause and let the owner
/// take over", never "refuse outright" — the owner may still do the step
/// by hand and hand the phone back through `TakeoverGate`.
///
/// Matching is a plain case-insensitive substring test with whitespace
/// removed, so "Apple Pay", "applepay" and "微信 支付" all match. That is
/// deliberately simple and will have false positives (a notes page titled
/// 银行地址); the keyword list is the owner's to edit, and an empty stored
/// list is respected as "match nothing" rather than refilled with defaults.
enum SensitiveGate {
    static let key = "flight.sensitiveGate.v2"
    private static let legacyKey = "flight.sensitiveGate"
    static let listKey = "flight.sensitiveGate.keywords"

    static var enabled: Bool {
        get {
            let store = UserDefaults.standard
            if let current = store.object(forKey: key) as? Bool { return current }
            // Carry an explicit value from the old key once, so an owner who
            // had switched the safety gate on does not lose it silently.
            if let old = store.object(forKey: legacyKey) as? Bool {
                store.set(old, forKey: key)
                return old
            }
            return false
        }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Banking, payment and password vocabulary, Chinese first because the
    /// owner's apps are mostly Chinese, then the English equivalents.
    /// Specific names (支付宝, 云闪付, PayPal) sit next to generic words
    /// (银行, payment) so a renamed app still has a chance to match.
    static let defaultKeywords: [String] = [
        "银行", "网银", "手机银行", "信用卡", "借记卡", "理财", "基金", "证券", "股票",
        "支付", "付款", "转账", "收款", "钱包", "支付宝", "微信支付", "云闪付",
        "密码", "钥匙串", "验证码", "身份验证",
        "bank", "banking", "payment", "apple pay", "paypal", "wallet",
        "password", "passcode", "keychain", "authenticator", "1password", "bitwarden",
        "brokerage", "trading",
    ]

    /// The owner's list, or the defaults when they have never edited it.
    /// Stored verbatim (trimmed, de-duplicated, order kept) so Settings can
    /// show exactly what will be matched.
    static var keywords: [String] {
        get {
            if let stored = UserDefaults.standard.stringArray(forKey: listKey) {
                return stored
            }
            return defaultKeywords
        }
        set {
            UserDefaults.standard.set(cleaned(newValue), forKey: listKey)
        }
    }

    static func resetKeywords() {
        UserDefaults.standard.removeObject(forKey: listKey)
    }

    @discardableResult
    static func addKeyword(_ word: String) -> Bool {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return false }
        var list = keywords
        let known = list.contains { normalized($0) == normalized(word) }
        guard !known else { return false }
        list.append(word)
        keywords = list
        return true
    }

    @discardableResult
    static func removeKeyword(_ word: String) -> Bool {
        var list = keywords
        let before = list.count
        list.removeAll { normalized($0) == normalized(word) }
        guard list.count != before else { return false }
        keywords = list
        return true
    }

    /// Raw match, ignoring the on/off switch. Settings uses this to preview
    /// what a keyword would catch; the call path uses `isSensitive` /
    /// `decision`, which respect the switch.
    static func matchedKeyword(in text: String) -> String? {
        let haystack = normalized(text)
        guard !haystack.isEmpty else { return nil }
        for word in keywords {
            let needle = normalized(word)
            if !needle.isEmpty, haystack.contains(needle) { return word }
        }
        return nil
    }

    /// Gate-aware checks: false whenever the gate is off, so callers can
    /// ask unconditionally before opening an app or acting on a screen.
    static func isSensitive(appName: String) -> Bool {
        guard enabled else { return false }
        return matchedKeyword(in: appName) != nil
    }

    static func isSensitive(text: String) -> Bool {
        guard enabled else { return false }
        return matchedKeyword(in: text) != nil
    }

    /// What the call should do next. `pauseForTakeover` carries the keyword
    /// that matched (for the log / history note) and the sentence to say to
    /// the owner; the caller then freezes gestures and moves
    /// `TakeoverGate` to requested, instead of cancelling the task.
    enum Decision: Equatable {
        case proceed
        case pauseForTakeover(keyword: String, message: String)
    }

    static func decision(appName: String? = nil, text: String? = nil) -> Decision {
        guard enabled else { return .proceed }
        for candidate in [appName, text] {
            guard let candidate, let hit = matchedKeyword(in: candidate) else { continue }
            let message = L.t(
                "This looks like a sensitive screen (\(hit)), so I stopped here. Please take over for this step, then hand it back to me.",
                "这看起来是敏感页面（\(hit)），我先停在这里。这一步请你亲自操作，完成后交还给我。")
            return .pauseForTakeover(keyword: hit, message: message)
        }
        return .proceed
    }

    private static func cleaned(_ words: [String]) -> [String] {
        var seen = Set<String>()
        var kept: [String] = []
        for word in words {
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            let mark = normalized(trimmed)
            guard !trimmed.isEmpty, !seen.contains(mark) else { continue }
            seen.insert(mark)
            kept.append(trimmed)
        }
        return kept
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace }
    }
}

// MARK: Manual takeover

/// The owner physically takes the phone mid-task, then hands it back.
///
/// This is not Pause. Pause (`setPaused` in RouterCall / GeminiLive) closes
/// the ears, cancels the running work and keeps only the line; resuming
/// starts fresh and the old task is explicitly not resumed. Takeover keeps
/// the call, the ears and the task context alive and freezes only the
/// gestures: the owner does the step the agent must not (Face ID, a bank
/// password, a payment confirmation), hands back, and the same task
/// continues from the new screen. Cancelling work on takeover would lose
/// exactly the context the hand-back needs.
///
/// States: `idle` → `requested` (agent or gate asked, waiting for the
/// owner) → `ownerControlling` → `handedBack` (owner returned the phone;
/// gestures allowed again, UI may show a notice) → `idle` once the caller
/// acknowledges. The owner may also grab the phone unasked:
/// `idle`/`handedBack` → `ownerControlling` directly. `reset()` is for
/// call end and returns to `idle` from anywhere.
///
/// One shared instance, because Router, Gemini and the UI all have to agree
/// on who is holding the phone; tests can still make their own.
@MainActor
final class TakeoverGate: ObservableObject {
    static let shared = TakeoverGate()

    enum Reason: Equatable {
        case sensitiveApp(keyword: String)
        case modelAsked
        case ownerAsked
        case stuckLoop
        case other(String)

        var text: String {
            switch self {
            case .sensitiveApp(let keyword):
                return L.t("sensitive screen (\(keyword))", "敏感页面（\(keyword)）")
            case .modelAsked:
                return L.t("the assistant asked", "助手请求接管")
            case .ownerAsked:
                return L.t("you took over", "你主动接管")
            case .stuckLoop:
                return L.t("the assistant was going in circles", "助手陷入循环")
            case .other(let note):
                return note
            }
        }
    }

    enum State: Equatable {
        case idle
        case requested(reason: Reason, at: Date)
        case ownerControlling(reason: Reason, since: Date)
        case handedBack(at: Date)
    }

    @Published private(set) var state: State = .idle

    /// Fired after every transition, for callers that would rather not
    /// observe the publisher (RouterCall / GeminiLive wiring).
    var onChange: ((State) -> Void)?

    init() {}

    /// Gestures must not run while the owner is being asked to take over or
    /// already has the phone. Listening and model calls may continue.
    var blocksActions: Bool {
        switch state {
        case .requested, .ownerControlling: return true
        case .idle, .handedBack: return false
        }
    }

    var statusText: String {
        switch state {
        case .idle:
            return L.t("The assistant is in control.", "助手操作中。")
        case .requested(let reason, _):
            return L.t("Waiting for you to take over: \(reason.text).",
                       "等待你接管：\(reason.text)。")
        case .ownerControlling(let reason, _):
            return L.t("You are in control (\(reason.text)). Hand it back when you are done.",
                       "你接管中（\(reason.text)），完成后交还即可。")
        case .handedBack:
            return L.t("Handed back. The assistant can continue.", "已交还，助手可以继续。")
        }
    }

    /// Ask the owner to take over. No-op (false) when a request is already
    /// pending or the owner already has the phone, so repeated gate hits
    /// do not stack up or overwrite the original reason.
    @discardableResult
    func request(reason: Reason) -> Bool {
        switch state {
        case .idle, .handedBack:
            move(to: .requested(reason: reason, at: Date()))
            return true
        case .requested, .ownerControlling:
            return false
        }
    }

    /// Convenience for the sensitive gate's decision.
    @discardableResult
    func requestForSensitive(keyword: String) -> Bool {
        request(reason: .sensitiveApp(keyword: keyword))
    }

    /// The owner has the phone now: either answering a request, or grabbing
    /// it unasked from idle / handedBack.
    @discardableResult
    func ownerTookOver() -> Bool {
        switch state {
        case .requested(let reason, _):
            move(to: .ownerControlling(reason: reason, since: Date()))
            return true
        case .idle, .handedBack:
            move(to: .ownerControlling(reason: .ownerAsked, since: Date()))
            return true
        case .ownerControlling:
            return false
        }
    }

    /// The owner returns the phone; the same task may continue.
    @discardableResult
    func handBack() -> Bool {
        guard case .ownerControlling = state else { return false }
        move(to: .handedBack(at: Date()))
        return true
    }

    /// The owner declines a pending request without taking over.
    @discardableResult
    func cancelRequest() -> Bool {
        guard case .requested = state else { return false }
        move(to: .idle)
        return true
    }

    /// Caller has seen the hand-back (e.g. resumed the task); back to idle.
    @discardableResult
    func acknowledgeHandback() -> Bool {
        guard case .handedBack = state else { return false }
        move(to: .idle)
        return true
    }

    /// Call ended or a new call starts: forget any takeover in flight.
    func reset() {
        guard state != .idle else { return }
        move(to: .idle)
    }

    private func move(to next: State) {
        state = next
        onChange?(next)
    }
}
