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
    struct RepeatGuard {
        private var lastName = ""
        private var lastArguments = ""
        private var lastTap: (x: Double, y: Double)?
        private(set) var streak = 0

        /// True when this step completes a stuck streak.
        mutating func note(name: String, arguments: String) -> Bool {
            let body = (try? JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any]
            if name == "tap", let x = (body?["x"] as? NSNumber)?.doubleValue,
               let y = (body?["y"] as? NSNumber)?.doubleValue {
                if let lastTap, abs(lastTap.x - x) <= 22, abs(lastTap.y - y) <= 22 {
                    streak += 1
                } else {
                    streak = 0
                }
                lastTap = (x, y)
            } else if name == lastName, arguments == lastArguments, name != "reply" {
                streak += 1
                lastTap = nil
            } else {
                streak = 0
                lastTap = nil
            }
            lastName = name
            lastArguments = arguments
            return streak >= 2
        }
    }

    // MARK: Instant Chinese commands (zero model)

    /// Whole-sentence stop phrases, ported from ActionParser.STOP_PHRASES.
    /// Heard while work runs, the caller cancels it and records the guard.
    static func isStopPhrase(_ words: String) -> Bool {
        stopPhrases.contains(normalized(words))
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
