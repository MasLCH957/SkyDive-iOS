import Foundation

/// Deterministic guards that keep a small or pricey model from spoiling a call.
/// Ported from NousResearch/Hermes-agent (MIT): agent/repetition_guard.py,
/// agent/empty_response_guard.py and the Markdown part of
/// speech/synthesis/text_normalize.py. Pure logic, no I/O, so it is unit-testable.
enum ModelGuards {
    // MARK: Repetition guard (Hermes agent/repetition_guard.py)

    /// Below this length the check does not run: short replies are never loops.
    static let minFragmentLength = 400
    /// Exact repeat window; far beyond ordinary phrasing reuse.
    static let repeatWindow = 60
    /// A repeating window must occur at least this often to matter.
    static let minRepeatCount = 5
    /// "Dominated" = repeated windows cover at least this share of the text.
    static let dominanceRatio = 0.5
    /// A finished reply is judged at this length, as on Hermes' stop path.
    static let stopPathMinChars = 16_000
    /// A live stream is judged on at most this much of its latest text.
    static let streamTailChars = 4 * stopPathMinChars
    private static let maxAnchorSamples = 32
    private static let maxAnchorMatches = 8

    /// True when a contiguous run of at least five exact repetitions covers at
    /// least half of the text, the signature of a model repetition loop.
    static func isRepetitionDominated(_ text: String) -> Bool {
        let n = text.count
        guard n >= minFragmentLength else { return false }
        if lineRepetitionDominated(text, n) { return true }
        let chars = Array(text)
        return windowCountDominated(chars, n) || periodicRunDominated(chars, n)
    }

    /// Runaway = dominated AND, when the text has line structure, at most half
    /// of its non-empty lines are distinct. Legitimately repetitive tables and
    /// asked-for repeats do not qualify.
    static func isRunawayRepetition(_ text: String) -> Bool {
        guard isRepetitionDominated(text) else { return false }
        let lines = nonEmptyLines(text)
        if lines.count < minRepeatCount { return true }
        return Set(lines).count * 2 <= lines.count
    }

    private static func nonEmptyLines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func lineRepetitionDominated(_ text: String, _ n: Int) -> Bool {
        var counts = [String: Int]()
        for line in nonEmptyLines(text) { counts[line, default: 0] += 1 }
        for (line, count) in counts where count >= minRepeatCount {
            if count * line.count * 2 >= n { return true }
        }
        return false
    }

    private static func windowCountDominated(_ chars: [Character], _ n: Int) -> Bool {
        let window = repeatWindow
        guard n >= window else { return false }
        let needed = max(minRepeatCount, Int(ceil(Double(n) * dominanceRatio / Double(window))))
        var counts = [String: Int]()
        counts.reserveCapacity(n - window + 1)
        for i in 0...(n - window) {
            let key = String(chars[i..<(i + window)])
            let c = (counts[key] ?? 0) + 1
            if c >= needed { return true }
            counts[key] = c
        }
        return false
    }

    private static func findWindow(_ hay: [Character], _ needle: [Character], from: Int, _ n: Int) -> Int? {
        let m = needle.count
        guard m > 0, from >= 0, from + m <= n else { return nil }
        let first = needle[0]
        var i = from
        while i + m <= n {
            if hay[i] == first {
                var j = 1
                while j < m, hay[i + j] == needle[j] { j += 1 }
                if j == m { return i }
            }
            i += 1
        }
        return nil
    }

    private static func expandRun(_ chars: [Character], _ n: Int, start: Int, period: Int, matched: Int) -> (Int, Int) {
        var left = start
        while left > 0, chars[left - 1] == chars[left - 1 + period] { left -= 1 }
        var right = start + matched
        while right + period < n, chars[right] == chars[right + period] { right += 1 }
        return (left, right + period)
    }

    private static func periodicRunDominated(_ chars: [Character], _ n: Int) -> Bool {
        let window = repeatWindow
        let maxStart = n - window
        guard maxStart >= 1 else { return false }
        let step = max(1, (maxStart + maxAnchorSamples - 2) / (maxAnchorSamples - 1))
        var starts = Array(stride(from: 0, through: maxStart, by: step))
        if starts.last != maxStart { starts.append(maxStart) }
        // Runs already expanded and rejected, as (left, right, period).
        var rejected = [(Int, Int, Int)]()
        for start in starts {
            let anchor = Array(chars[start..<(start + window)])
            var searchFrom = start + 1
            for _ in 0..<maxAnchorMatches {
                guard let match = findWindow(chars, anchor, from: searchFrom, n) else { break }
                let period = match - start
                searchFrom = match + 1
                if rejected.contains(where: { $0.0 <= start && start < $0.1 && period % $0.2 == 0 }) { continue }
                let (left, right) = expandRun(chars, n, start: start, period: period, matched: window)
                if right - left >= minRepeatCount * period, Double(right - left) >= Double(n) * dominanceRatio { return true }
                rejected.append((left, right, period))
            }
        }
        return false
    }

    // MARK: Empty-response guard (Hermes agent/empty_response_guard.py)

    /// One observed empty completion within the current streak.
    struct EmptyAttempt {
        let finish: String
        let usagePresent: Bool
        let zeroOutput: Bool
        let observed: Bool
    }

    /// Recognises a deterministic-empty streak and bounds retries. Fail-open:
    /// mixed evidence keeps the normal retry budget.
    struct EmptyResponseGuard {
        static let defaultBudget = 2
        let budget: Int
        private(set) var attempts = [EmptyAttempt]()
        private(set) var retries = 0

        init(budget: Int = EmptyResponseGuard.defaultBudget) { self.budget = max(0, budget) }

        mutating func reset() {
            attempts.removeAll()
            retries = 0
        }

        /// True when >= 2 consecutive attempts share one finish reason and the
        /// evidence proves the model produced nothing: usage says zero output
        /// tokens with no reasoning seen, or there is no usage at all but
        /// nothing was observed either.
        var deterministic: Bool {
            guard attempts.count >= 2 else { return false }
            let finish = attempts[0].finish
            guard attempts.allSatisfy({ $0.finish == finish }) else { return false }
            let byUsage = attempts.allSatisfy { $0.usagePresent && $0.zeroOutput }
            let byResponse = attempts.allSatisfy { !$0.usagePresent && !$0.observed }
            return byUsage || byResponse
        }

        /// Record one empty completion. Returns true when another request is worth making.
        mutating func record(finish: String, outputTokens: Int?, observed: Bool) -> Bool {
            let usagePresent = outputTokens != nil
            let zeroOutput = usagePresent && outputTokens == 0 && !observed
            attempts.append(EmptyAttempt(finish: finish, usagePresent: usagePresent, zeroOutput: zeroOutput, observed: observed))
            if deterministic { return false }
            if retries >= budget { return false }
            retries += 1
            return true
        }
    }

    // MARK: Runaway stream watch (Hermes agent/repetition_guard.py RunawayStreamWatch)

    /// Applies the stop-path criterion while text streams. First check at
    /// stopPathMinChars, then at most one tail window apart; only the tail is
    /// kept, so memory and work stay bounded however long the reply grows.
    struct RunawayStreamWatch {
        private var parts = [String]()
        private var chars = 0
        private var nextCheck = ModelGuards.stopPathMinChars
        private(set) var tripped = false

        /// Add one delta; true once the stream has become a runaway loop.
        mutating func feed(_ text: String) -> Bool {
            guard !tripped, !text.isEmpty else { return tripped }
            parts.append(text)
            chars += text.count
            guard chars >= nextCheck else { return false }
            nextCheck = chars + min(chars, ModelGuards.streamTailChars)
            let tail = String(parts.joined().suffix(ModelGuards.streamTailChars))
            parts = [tail]
            tripped = ModelGuards.isRunawayRepetition(tail)
            return tripped
        }
    }
}

/// Turns an assistant's formatted answer into plain words for the voice.
/// Markdown markers, URLs, code fences and emoji are for the eye, not the ear;
/// Hermes (speech/synthesis/text_normalize.py) strips them before TTS and so do we.
enum VoiceScript {
    static func speakable(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        var text = raw
        // Fenced code blocks are not spoken.
        text = replace(text, "```[\\s\\S]*?```", " ")
        // Images keep their alt text, links keep their label.
        text = replace(text, "!\\[([^\\]]*)\\]\\([^)]*\\)", " $1 ")
        text = replace(text, "\\[([^\\]]+)\\]\\([^)]*\\)", "$1")
        // Bare URLs and media paths are silence.
        text = replace(text, "https?://\\S+", "")
        text = replace(text, "(?m)^MEDIA:\\S+", "")
        text = replace(text, "`([^`]+)`", "$1")
        text = replace(text, "\\*\\*(.+?)\\*\\*", "$1")
        text = replace(text, "__(.+?)__", "$1")
        text = replace(text, "(?<!\\*)\\*(?!\\*)(.+?)(?<!\\*)\\*(?!\\*)", "$1")
        text = replace(text, "~~(.+?)~~", "$1")
        // Headings, quotes, list bullets and rules lose their markers.
        text = replace(text, "(?m)^[ \\t]{0,3}#{1,6}[ \\t]+(.+?)[ \\t]*#*[ \\t]*$", "$1")
        text = replace(text, "(?m)^\\s*>\\s?", "")
        text = replace(text, "(?m)^\\s*(?:[-*+]|\\d+[.)])\\s+", "")
        text = replace(text, "(?m)^\\s*[-*_]{3,}\\s*$", "")
        text = replace(text, "\\s*\\|\\s*", "; ")
        // Symbols a voice trips over.
        text = text.replacingOccurrences(of: "→", with: " to ")
        text = text.replacingOccurrences(of: "⇒", with: " to ")
        text = text.replacingOccurrences(of: "≈", with: " about ")
        text = text.replacingOccurrences(of: "&", with: " and ")
        text = text.replacingOccurrences(of: "…", with: "...")
        text = dropEmoji(text)
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replace(_ text: String, _ pattern: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    private static func dropEmoji(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            let v = scalar.value
            let pictograph = (0x1F000...0x1FAFF).contains(v) || (0x2600...0x27BF).contains(v) || (0x1F1E6...0x1F1FF).contains(v)
            let joiner = v == 0xFE0F || v == 0xFE0E || v == 0x200D || v == 0x20E3
            if pictograph || joiner { out.append(" ") } else { out.append(scalar) }
        }
        return String(out)
    }
}
