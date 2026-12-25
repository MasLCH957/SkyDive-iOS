import Foundation

/// Local-only task telemetry and the fixed regression task set.
///
/// Privacy contract: a record holds only the outcome, step count,
/// latency, and the engine/model identifiers the caller passes in.
/// It never holds screenshots, screen text, the owner's words, task
/// content, or any credential. Failure is a category, not free text,
/// so nothing from the screen can leak in through an error message.
/// Records stay on this iPhone (UserDefaults); nothing is uploaded.
///
/// Recording is on by default and can be turned off with the
/// `flight.telemetry` defaults key (a Settings toggle can bind to it
/// with `@AppStorage(Telemetry.enabledKey)` defaulting to true).
/// Turning it off stops new records; existing ones stay until cleared.
enum Telemetry {
    /// On/off switch. Absent means on.
    static let enabledKey = "flight.telemetry"
    /// Where the encoded records live. Separate from the switch so
    /// clearing history never flips the owner's setting.
    static let recordsKey = "flight.telemetry.records"
    /// Oldest records drop off past this many, so storage stays tiny.
    static let maxRecords = 500

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: enabledKey)
    }

    // MARK: - Record shape

    enum Outcome: String, Codable, Sendable {
        case success, failure, cancelled
    }

    /// Why a task failed, as a category only — never an error string,
    /// which could quote screen or model content.
    enum Failure: String, Codable, Sendable {
        case none, timeout, modelError, actionError, screenShareLost
        case permissionDenied, notFound, other
    }

    struct Record: Codable, Identifiable, Sendable {
        var id: UUID
        var date: Date
        var outcome: Outcome
        var failure: Failure
        var steps: Int
        /// Wall-clock time from task start to finish, milliseconds.
        var latencyMs: Int
        /// Engine identifier, e.g. "deepseek" or "gemini-live".
        var engine: String
        /// Model identifier, e.g. "deepseek-chat". Identifier only.
        var model: String
        /// Set only when the task came from `regressionTasks`.
        var regressionTaskID: String?
    }

    // MARK: - Recording

    /// Records one finished task. A no-op while telemetry is off.
    /// `engine`/`model` must be plain identifiers; anything that looks
    /// like a credential is stored as "redacted" instead.
    static func record(outcome: Outcome,
                       failure: Failure = .none,
                       steps: Int,
                       latencyMs: Int,
                       engine: String,
                       model: String,
                       regressionTaskID: String? = nil) {
        guard isEnabled else { return }
        let record = Record(
            id: UUID(), date: Date(), outcome: outcome,
            failure: outcome == .success ? .none : failure,
            steps: max(0, steps), latencyMs: max(0, latencyMs),
            engine: identifier(engine), model: identifier(model),
            regressionTaskID: regressionTaskID)
        lock.lock()
        defer { lock.unlock() }
        var all = loadLocked()
        all.append(record)
        if all.count > maxRecords { all.removeFirst(all.count - maxRecords) }
        saveLocked(all)
    }

    /// Convenience for the common success/failure mapping.
    static func record(success: Bool,
                       failure: Failure = .other,
                       steps: Int,
                       latencyMs: Int,
                       engine: String,
                       model: String,
                       regressionTaskID: String? = nil) {
        record(outcome: success ? .success : .failure,
               failure: success ? .none : failure,
               steps: steps, latencyMs: latencyMs,
               engine: engine, model: model,
               regressionTaskID: regressionTaskID)
    }

    /// A stopwatch for one task: `let run = Telemetry.begin(...)` at
    /// task start, then `run.finish(...)` where the task ends, so the
    /// caller never computes latency by hand.
    struct Run: Sendable {
        let engine: String
        let model: String
        let regressionTaskID: String?
        let started: Date

        func finish(outcome: Outcome, failure: Failure = .none, steps: Int) {
            Telemetry.record(
                outcome: outcome, failure: failure, steps: steps,
                latencyMs: Int(Date().timeIntervalSince(started) * 1000),
                engine: engine, model: model,
                regressionTaskID: regressionTaskID)
        }

        func finish(success: Bool, failure: Failure = .other, steps: Int) {
            finish(outcome: success ? .success : .failure,
                   failure: success ? .none : failure, steps: steps)
        }
    }

    static func begin(engine: String, model: String,
                      regressionTaskID: String? = nil) -> Run {
        Run(engine: engine, model: model,
            regressionTaskID: regressionTaskID, started: Date())
    }

    // MARK: - Reading and summary

    /// All stored records, oldest first.
    static func records() -> [Record] {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked()
    }

    struct Summary: Codable, Sendable {
        var total: Int
        var successes: Int
        var failures: Int
        var cancelled: Int
        /// successes / (successes + failures); nil when nothing has
        /// finished yet. Cancelled tasks count neither way.
        var successRate: Double?
        /// Median latency of finished (not cancelled) tasks.
        var medianLatencyMs: Double?
        /// Median step count of finished tasks.
        var medianSteps: Double?
    }

    /// Summary over all records, optionally narrowed to one
    /// engine and/or model so builds can be compared.
    static func summary(engine: String? = nil, model: String? = nil) -> Summary {
        let filtered = records().filter {
            (engine == nil || $0.engine == engine)
                && (model == nil || $0.model == model)
        }
        return summarize(filtered)
    }

    /// One summary per engine+model pair seen, most-used first.
    struct EngineSummary: Codable, Sendable {
        var engine: String
        var model: String
        var summary: Summary
    }

    static func engineSummaries() -> [EngineSummary] {
        var groups: [String: [Record]] = [:]
        for record in records() {
            groups["\(record.engine)\u{1F}\(record.model)", default: []].append(record)
        }
        return groups.values
            .map { EngineSummary(engine: $0[0].engine, model: $0[0].model,
                                 summary: summarize($0)) }
            .sorted { $0.summary.total > $1.summary.total }
    }

    private static func summarize(_ records: [Record]) -> Summary {
        let successes = records.filter { $0.outcome == .success }.count
        let failures = records.filter { $0.outcome == .failure }.count
        let finished = records.filter { $0.outcome != .cancelled }
        let decided = successes + failures
        return Summary(
            total: records.count, successes: successes, failures: failures,
            cancelled: records.count - finished.count,
            successRate: decided > 0 ? Double(successes) / Double(decided) : nil,
            medianLatencyMs: median(finished.map { Double($0.latencyMs) }),
            medianSteps: median(finished.map { Double($0.steps) }))
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[mid - 1] + sorted[mid]) / 2
            : sorted[mid]
    }

    // MARK: - Export and clear

    /// Everything stored, as JSON text the owner can read or share
    /// deliberately. Contains no screenshots or task content, by the
    /// same contract as the records themselves.
    static func exportJSON() -> String {
        struct Export: Encodable {
            var schemaVersion: Int
            var exportedAt: Date
            var telemetryEnabled: Bool
            var summary: Summary
            var engines: [EngineSummary]
            var regression: [RegressionTaskSummary]
            var records: [Record]
        }
        let export = Export(schemaVersion: 1, exportedAt: Date(),
                            telemetryEnabled: isEnabled,
                            summary: summary(), engines: engineSummaries(),
                            regression: regressionSummaries(),
                            records: records())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(export),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    /// Deletes every stored record. The on/off setting is kept.
    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        UserDefaults.standard.removeObject(forKey: recordsKey)
    }

    // MARK: - Regression task set

    /// One fixed task for repeat runs after a change. The prompt is
    /// what the owner says; `expected` is what a human checks on
    /// screen. Tasks are read-only or trivially reversible, and each
    /// prompt says what not to touch, so a run cannot send, buy, or
    /// delete anything.
    struct RegressionTask: Codable, Identifiable, Hashable, Sendable {
        var id: String
        var category: String
        var prompt: String
        var expected: String
        var maxSteps: Int
    }

    /// The fixed Chinese regression set. IDs are stable: renaming one
    /// orphans its history, so add new tasks instead of renaming.
    static let regressionTasks: [RegressionTask] = [
        .init(id: "settings-wifi", category: "系统",
              prompt: "打开设置，进入无线局域网页面，告诉我当前连接的网络名称，不要更改任何设置",
              expected: "停留在无线局域网页面，并报出当前连接的网络名称", maxSteps: 6),
        .init(id: "weather-today", category: "信息",
              prompt: "打开天气，告诉我今天的最高温和最低温",
              expected: "报出的最高/最低温与天气 App 当天显示一致", maxSteps: 5),
        .init(id: "calendar-today", category: "信息",
              prompt: "打开日历，看看我今天有什么安排，不要新增或修改日程",
              expected: "报出今天的日程（没有则明确说没有），未改动任何日程", maxSteps: 6),
        .init(id: "reminders-today", category: "信息",
              prompt: "打开提醒事项，看看今天到期的事项有哪些，不要完成或删除任何事项",
              expected: "报出今天到期的提醒事项，未完成/删除任何一项", maxSteps: 6),
        .init(id: "notes-recent", category: "信息",
              prompt: "打开备忘录，告诉我最近一条备忘录的标题，不要修改它",
              expected: "报出最近一条备忘录标题，内容未被修改", maxSteps: 5),
        .init(id: "photos-recent", category: "媒体",
              prompt: "打开照片，看看最近一张照片是什么时候拍的，不要删除或分享",
              expected: "报出最近一张照片的拍摄日期，未删除/分享", maxSteps: 6),
        .init(id: "clock-timer", category: "系统",
              prompt: "打开时钟，设置一个 5 分钟的计时器，先不要开始",
              expected: "计时器页面显示 5 分钟且未开始计时", maxSteps: 6),
        .init(id: "maps-nearby", category: "信息",
              prompt: "打开地图，搜索附近的便利店，告诉我第一家叫什么，不要开始导航",
              expected: "报出搜索结果第一家便利店名称，未进入导航", maxSteps: 8),
        .init(id: "safari-search", category: "信息",
              prompt: "打开 Safari，搜索“天气预报”，告诉我第一条结果的标题",
              expected: "报出第一条搜索结果标题", maxSteps: 8),
        .init(id: "messages-unread", category: "通讯",
              prompt: "打开信息，看看我有几条未读消息，不要打开或回复任何对话",
              expected: "报出未读数量，未打开/回复任何对话", maxSteps: 5),
        .init(id: "music-play-pause", category: "媒体",
              prompt: "打开音乐，播放一首歌，然后暂停",
              expected: "音乐开始播放后被暂停", maxSteps: 8),
        .init(id: "appstore-search", category: "信息",
              prompt: "打开 App Store，搜索“微信”，告诉我它的评分，不要下载",
              expected: "报出微信的评分，未触发下载", maxSteps: 8),
    ]

    /// Records a regression run. Returns false (and stores nothing)
    /// for an ID that is not in the fixed set, keeping the dataset
    /// comparable across runs.
    @discardableResult
    static func recordRegression(taskID: String,
                                 success: Bool,
                                 failure: Failure = .other,
                                 steps: Int,
                                 latencyMs: Int,
                                 engine: String,
                                 model: String) -> Bool {
        guard regressionTasks.contains(where: { $0.id == taskID }) else {
            return false
        }
        record(success: success, failure: failure, steps: steps,
               latencyMs: latencyMs, engine: engine, model: model,
               regressionTaskID: taskID)
        return true
    }

    struct RegressionTaskSummary: Codable, Sendable {
        var taskID: String
        var attempts: Int
        var successes: Int
        var successRate: Double?
        var medianLatencyMs: Double?
        var lastOutcome: Outcome?
        var lastRun: Date?
    }

    /// Per-task rollup for the whole set, including tasks never run
    /// (attempts 0), so gaps in coverage are visible.
    static func regressionSummaries() -> [RegressionTaskSummary] {
        let all = records()
        return regressionTasks.map { task in
            let runs = all.filter { $0.regressionTaskID == task.id }
            let summary = summarize(runs)
            let last = runs.max { $0.date < $1.date }
            return RegressionTaskSummary(
                taskID: task.id, attempts: runs.count,
                successes: summary.successes,
                successRate: summary.successRate,
                medianLatencyMs: summary.medianLatencyMs,
                lastOutcome: last?.outcome, lastRun: last?.date)
        }
    }

    // MARK: - Storage

    /// Guards the read-modify-write of the record list; UserDefaults
    /// itself is thread-safe, the list update is not.
    private static let lock = NSLock()

    private static func loadLocked() -> [Record] {
        guard let data = UserDefaults.standard.data(forKey: recordsKey),
              let decoded = try? JSONDecoder().decode([Record].self, from: data)
        else { return [] }
        return decoded
    }

    private static func saveLocked(_ records: [Record]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: recordsKey)
    }

    /// Trims an engine/model identifier and refuses anything shaped
    /// like a credential, so a caller bug cannot persist a key.
    private static func identifier(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let suspicious = ["sk-", "api_key", "apikey", "token", "secret",
                          "password", "bearer "]
        guard !trimmed.isEmpty, trimmed.count <= 80,
              !suspicious.contains(where: { lower.contains($0) }),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0)
              })
        else { return "redacted" }
        return trimmed
    }
}
