import Foundation

/// MiniSkydive brain pieces ported to this fork (stage 1 of the iOS rebuild).
///
/// Adapted from MiG-NJU/MiniSkydive (Apache License 2.0):
/// - slow-reflection JSON verdict + tolerant parsing
///   (src/skydive_agent/agent/reflector.py, android .../brain/SkydiveMobileBrain.kt)
/// - duplicate-action streak guard (SkydiveMobileBrain.duplicateActionStreak)
/// - zero-model instant stop phrases (android .../brain/ActionParser.kt STOP_PHRASES)
/// - Chinese instant commands, following its EARLY_ACTION_PREFIXES idea
///   (打开/返回/回到桌面/往下滑…) but only for whole sentences, so a longer
///   request still goes to the model.
///
/// The action protocol stays this fork's DeepSeek tool calls; only the loop
/// discipline around them is ported. See the design doc in the goal workspace.
enum MiniBrain {

    // MARK: Slow reflection (SLOW_REFLECT)

    /// The reflector's verdict, same three fields as MiniSkydive.
    struct Decision: Equatable {
        var taskCompleted: Bool
        var shouldContinue: Bool
        var nextActionPlan: String
    }

    /// User-turn text for one reflection call. The latest screenshot rides
    /// along as the picture part, exactly like a fast step.
    static func reflectPrompt(goal: String, lastAction: String) -> String {
        """
        [MODE: SLOW_REFLECT]
        You are the strict verifier, not the actor. The owner's goal: \(goal)
        Last action taken: \(lastAction.isEmpty ? "none" : lastAction)
        Inspect the latest screenshot and judge from what is visibly on it whether EVERY part of the goal is genuinely achieved. Never say the task is completed if the requested change has not visibly happened, or if the actor only replied without acting. If more steps are needed, write a concrete ordered plan (name the exact control to tap next and what should appear after). If truly blocked or waiting on the owner, say so in the plan.
        Return a SINGLE valid JSON object ONLY, no markdown fences, no extra text:
        {"task_completed": true/false, "should_continue": true/false, "next_action_plan": "..."}
        """
    }

    /// Tolerant parse, ported from reflector.py `_extract_json_dict`:
    /// strip code fences, else grab the outermost {...}; accept the alias
    /// keys need_continue / next_step. Nil means unusable — the caller
    /// degrades to carrying on without a verdict.
    static func parseDecision(_ raw: String) -> Decision? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(of: "^```(?:json)?\\s*|\\s*```$",
                                             with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
        if object == nil, let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close {
            object = (try? JSONSerialization.jsonObject(with: Data(text[open...close].utf8))) as? [String: Any]
        }
        guard let object else { return nil }
        func flag(_ keys: [String]) -> Bool? {
            for key in keys {
                if let value = object[key] as? Bool { return value }
                if let value = object[key] as? NSNumber { return value.boolValue }
                if let value = object[key] as? String {
                    if value.lowercased() == "true" { return true }
                    if value.lowercased() == "false" { return false }
                }
            }
            return nil
        }
        guard let completed = flag(["task_completed"]) else { return nil }
        let cont = flag(["should_continue", "need_continue"]) ?? !completed
        let plan = (object["next_action_plan"] as? String) ?? (object["next_step"] as? String) ?? ""
        return Decision(taskCompleted: completed, shouldContinue: cont,
                        nextActionPlan: plan.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Fast steps between reflections, and the most reflections one request
    /// may spend. MiniSkydive's Android brain uses MAX_FAST_BURST = 6; the
    /// cap is ours, so a wrong verdict can't loop forever or run up cost.
    static let fastBurst = 6
    static let maxReflections = 3

    // MARK: Duplicate-action guard

    /// Watches the steps of one request. The same tap spot three times, or
    /// the identical step three times, means the actor is stuck: the caller
    /// forces a reflection instead of letting it keep poking. Coordinates
    /// are thousandths here; MiniSkydive's 24px tolerance on a ~1080px-wide
    /// screenshot is about 22 thousandths.
    ///
    /// It also watches for an A-B-A-B alternation (open a page, go back,
    /// open it again, go back…), which the streak alone never catches
    /// because no two neighbours are equal. Two full alternations of two
    /// different steps count as stuck the same way. `wait`, `reply` and
    /// `ignore` are left out of the sequence: waiting between taps is
    /// normal, and words are not screen actions.
    struct RepeatGuard {
        private var lastName = ""
        private var lastArguments = ""
        private var lastTap: (x: Double, y: Double)?
        private(set) var streak = 0
        /// True while the last steps form an A-B-A-B cycle.
        private(set) var alternating = false
        /// How many steps the current alternation has run for (0 if none).
        private(set) var cycleLength = 0
        private var recent: [Step] = []

        private struct Step {
            var name: String
            var arguments: String
            var tap: (x: Double, y: Double)?

            func matches(_ other: Step) -> Bool {
                if let tap, let otherTap = other.tap {
                    return abs(tap.x - otherTap.x) <= 22 && abs(tap.y - otherTap.y) <= 22
                }
                return tap == nil && other.tap == nil
                    && name == other.name && arguments == other.arguments
            }
        }

        /// True when this step completes a stuck streak or an A-B-A-B cycle.
        mutating func note(name: String, arguments: String) -> Bool {
            let body = (try? JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any]
            var tap: (x: Double, y: Double)? = nil
            if name == "tap", let x = (body?["x"] as? NSNumber)?.doubleValue,
               let y = (body?["y"] as? NSNumber)?.doubleValue {
                tap = (x, y)
            }
            if let tap {
                if let lastTap, abs(lastTap.x - tap.x) <= 22, abs(lastTap.y - tap.y) <= 22 {
                    streak += 1
                } else {
                    streak = 0
                }
                lastTap = tap
            } else if name == lastName, arguments == lastArguments, name != "reply" {
                streak += 1
                lastTap = nil
            } else {
                streak = 0
                lastTap = nil
            }
            lastName = name
            lastArguments = arguments
            noteCycle(Step(name: name, arguments: arguments, tap: tap))
            return streak >= 2 || alternating
        }

        mutating func reset() {
            lastName = ""
            lastArguments = ""
            lastTap = nil
            streak = 0
            alternating = false
            cycleLength = 0
            recent = []
        }

        /// Keep the last dozen action steps and check the tail for
        /// A-B-A-B with A and B genuinely different (A-A-A-A is the
        /// streak's job). Tap steps match within the same 22-thousandths
        /// tolerance as the streak, so a jittery re-tap still counts as A.
        private mutating func noteCycle(_ step: Step) {
            guard !["wait", "reply", "ignore"].contains(step.name) else { return }
            recent.append(step)
            if recent.count > 12 { recent.removeFirst(recent.count - 12) }
            alternating = false
            cycleLength = 0
            guard recent.count >= 4 else { return }
            let tail = Array(recent.suffix(4))
            let a = tail[0], b = tail[1]
            guard !a.matches(b), a.matches(tail[2]), b.matches(tail[3]) else { return }
            alternating = true
            cycleLength = 4
            // Extend backwards while the alternation holds, for reporting.
            var index = recent.count - 5
            var expectA = false
            while index >= 0 {
                let wanted = expectA ? a : b
                guard recent[index].matches(wanted) else { break }
                cycleLength += 1
                expectA.toggle()
                index -= 1
            }
        }
    }

    // MARK: History compression (hysteresis)

    /// One history turn as plain text, for callers that keep their own
    /// shape. RouterCall's `[[String: Any]]` history goes through
    /// `compressedMessages` instead, which keeps kept messages verbatim.
    struct HistoryTurn: Equatable {
        var role: String
        var text: String
    }

    /// Compress only past the high watermark, and then all the way down
    /// near the low one. The gap is the hysteresis: after a compression
    /// the history can grow for a long while before the next one, so the
    /// summary placeholder at the head stays byte-for-byte identical
    /// between compressions and a provider KV cache keeps hitting the
    /// shared prefix instead of being invalidated every turn. Defaults
    /// match RouterCall's old trim trigger (160) with a lower target.
    static let historyHighWatermark = 160
    static let historyLowWatermark = 60

    static func shouldCompress(count: Int, threshold: Int = historyHighWatermark) -> Bool {
        count > threshold
    }

    /// Pure: same input, same output, no clock, no randomness, no store.
    /// At or under `threshold` the input returns unchanged. Over it, the
    /// oldest turns fold into one summary placeholder turn and the most
    /// recent `keepRecent` turns survive verbatim, so the result lands
    /// near `keepRecent + 1`, well under the threshold. A `keepRecent` at
    /// or over the threshold is clamped below it, or compression could
    /// never get under the trigger and would rerun every turn.
    static func compressedHistory(_ turns: [HistoryTurn],
                                  threshold: Int = historyHighWatermark,
                                  keepRecent: Int = historyLowWatermark) -> [HistoryTurn] {
        guard let cut = cutIndex(count: turns.count, threshold: threshold, keepRecent: keepRecent)
        else { return turns }
        let dropped = Array(turns.prefix(cut))
        let summary = HistoryTurn(role: "user", text: summaryText(dropped))
        return [summary] + Array(turns.suffix(from: cut))
    }

    /// The same compression for OpenAI-shaped message dictionaries.
    /// Leading system messages stay verbatim at the head (they are the
    /// cache prefix), then one summary message, then the kept tail
    /// verbatim. The cut advances past orphan tool results and assistant
    /// tool-call turns so a result never survives without its step,
    /// mirroring RouterCall's old trim. The threshold counts non-system
    /// messages only. Pictures in kept messages are the caller's problem:
    /// RouterCall never stores them in history.
    static func compressedMessages(_ messages: [[String: Any]],
                                   threshold: Int = historyHighWatermark,
                                   keepRecent: Int = historyLowWatermark) -> [[String: Any]] {
        var head: [[String: Any]] = []
        var rest = messages
        while let first = rest.first, first["role"] as? String == "system" {
            head.append(first)
            rest.removeFirst()
        }
        guard var cut = cutIndex(count: rest.count, threshold: threshold, keepRecent: keepRecent)
        else { return messages }
        let planned = cut
        while cut < rest.count {
            let role = rest[cut]["role"] as? String ?? ""
            if role == "user" { break }
            cut += 1
        }
        if cut >= rest.count {
            // One long request with no fresh user turn in the tail: keep
            // the planned cut, only stepping over orphan tool results.
            cut = planned
            while cut < rest.count, rest[cut]["role"] as? String == "tool" {
                cut += 1
            }
        }
        guard cut < rest.count else { return messages }
        let dropped = Array(rest.prefix(cut)).map { message in
            HistoryTurn(role: message["role"] as? String ?? "",
                        text: message["content"] as? String ?? "")
        }
        let summary: [String: Any] = ["role": "user", "content": summaryText(dropped)]
        return head + [summary] + Array(rest.suffix(from: cut))
    }

    /// Where the kept tail starts, or nil when no compression is due.
    private static func cutIndex(count: Int, threshold: Int, keepRecent: Int) -> Int? {
        guard count > threshold, threshold > 1 else { return nil }
        let keep = min(max(keepRecent, 1), threshold - 1)
        return count - keep
    }

    /// Deterministic extractive placeholder: how much was dropped and the
    /// owner's own requests in it, each clipped, total capped. No model
    /// call (compression must not cost a request), no timestamps (they
    /// would change the prefix). A previous placeholder folds in as one
    /// clipped snippet, so repeated compressions degrade gracefully
    /// instead of dropping the earliest goals outright. Model-facing, so
    /// English, like the other bracketed history notes.
    private static func summaryText(_ dropped: [HistoryTurn]) -> String {
        var snippets: [String] = []
        var used = 0
        for turn in dropped where turn.role == "user" {
            let flat = turn.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !flat.isEmpty else { continue }
            let clip = String(flat.prefix(flat.hasPrefix(summaryPrefix) ? 240 : 80))
            guard used + clip.count <= 600 else { break }
            snippets.append(clip)
            used += clip.count
        }
        var text = "\(summaryPrefix) \(dropped.count) earlier turns were folded into this note to save space."
        if !snippets.isEmpty {
            text += " The owner's earlier requests included: " + snippets.joined(separator: " | ")
        }
        text += " The screen now is the truth; do not resume folded tasks unless asked again.]"
        return text
    }

    private static let summaryPrefix = "[Earlier history compressed:"

    // MARK: Instant Chinese commands (zero model)

    /// Whole-sentence stop phrases, ported from ActionParser.STOP_PHRASES.
    /// Heard while work runs, the caller cancels it and records the guard.
    static func isStopPhrase(_ words: String) -> Bool {
        stopPhrases.contains(normalized(words))
    }
    static func isResumePhrase(_ words: String) -> Bool {
        ["继续", "继续吧", "接着", "接着来", "恢复", "resume", "continue", "goon"].contains(normalized(words))
    }
    private static let stopPhrases: Set<String> = [
        "停", "停下", "停一下", "停下来", "暂停", "停止", "停止操作", "停止运行",
        "别动", "不要动", "别乱动", "别点了", "别操作了", "别执行了",
        "算了", "取消", "不用了", "不做了", "结束", "结束任务", "退出操作", "退出任务",
        "stop", "cancel", "halt", "abort", "pause",
    ]

    /// Whole sentences that mean exactly one step, in Chinese. Anything
    /// longer is a real request and belongs to the model. App names go
    /// through LaunchName like the English path; a name that isn't an app
    /// simply doesn't open, and the model path takes over on failure.
    static func instantChinese(_ words: String) -> Gesture? {
        var plain = normalized(words)
        for extra in ["请", "帮我", "麻烦"] where plain.hasPrefix(extra) { plain.removeFirst(extra.count) }
        for extra in ["吧", "啊", "呢", "呀", "哦", "一下"] where plain.hasSuffix(extra) { plain.removeLast(extra.count) }
        switch plain {
        // No bare "主屏幕" either: a place named in an answer is not an order.
        case "回桌面", "回到桌面", "返回桌面", "去桌面", "回到主屏幕": return .home
        case "返回", "后退", "上一页", "返回上一页": return .drag(0.004, 0.5, 0.72, 0.5, 0.2)
        case "往下滑", "向下滑", "下滑", "往下翻", "下一页": return .drag(0.5, 0.72, 0.5, 0.28, 0.16)
        case "往上滑", "向上滑", "上滑", "往上翻": return .drag(0.5, 0.28, 0.5, 0.72, 0.16)
        default: break
        }
        for verb in ["打开", "启动", "切换到", "进入"] where plain.hasPrefix(verb) {
            let name = String(plain.dropFirst(verb.count))
            // More than a name is a longer request ("打开微信给妈妈发消息").
            guard !name.isEmpty, name.count <= 12,
                  !name.contains(where: { "给和然后再就把帮发看找搜点".contains($0) }),
                  LaunchName.valid(name) else { return nil }
            return .open(name)
        }
        return nil
    }

    /// Drop spaces and sentence punctuation, as ActionParser does, so
    /// "停下。" and "停 下" match the same phrase.
    private static func normalized(_ words: String) -> String {
        words.lowercased().filter { !$0.isWhitespace && !"。，！？,.!?…~～、".contains($0) }
    }
}
