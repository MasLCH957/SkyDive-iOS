import Foundation
import SwiftUI
import UIKit

/// Developer test console log: task steps, deliveries, soft-pause triggers
/// and reply summaries, kept on this phone so a failed run can be copied
/// and sent for diagnosis. Never records API keys; anything that looks
/// like one is redacted before it is stored.
enum DevLog {
    private static let key = "flight.devLog"
    private static let cap = 400
    /// Recursive so `add` can call `stored` while holding it. All writers today
    /// are on the main actor; the lock keeps a future background caller from
    /// losing lines in a read-modify-write race.
    private static let lock = NSRecursiveLock()
    private static let reportKey = "flight.lastReport"
    /// Millisecond wall-clock stamps, so log lines line up with report Steps.
    private static let stampFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "HH:mm:ss.SSS"
        return format
    }()

    static func add(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        var lines = stored
        lines.append("[\(stampFormat.string(from: Date()))] " + redact(String(line.prefix(300))))
        stored = Array(lines.suffix(cap))
    }

    /// The newest flight/check report, kept so the console can copy it later
    /// (the in-memory report disappears when the call screen is dismissed).
    static var lastReport: String {
        get {
            lock.lock(); defer { lock.unlock() }
            return UserDefaults.standard.string(forKey: reportKey) ?? ""
        }
        set {
            lock.lock(); defer { lock.unlock() }
            if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: reportKey) }
            else { UserDefaults.standard.set(String(newValue.prefix(24000)), forKey: reportKey) }
        }
    }

    static var stored: [String] {
        get {
            lock.lock(); defer { lock.unlock() }
            return UserDefaults.standard.stringArray(forKey: key) ?? []
        }
        set {
            lock.lock(); defer { lock.unlock() }
            UserDefaults.standard.set(newValue, forKey: key)
        }
    }

    static func clear() {
        lock.lock(); defer { lock.unlock() }
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Tool arguments with a typed `"text"` value masked, so messages, codes
    /// and passwords typed for the owner never reach the log.
    private static let textField = try? NSRegularExpression(pattern: "\"text\"\\s*:\\s*\"(?:[^\"\\\\]|\\\\.)*\"")
    static func masked(_ raw: String) -> String {
        guard let pattern = textField else { return raw }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        return pattern.stringByReplacingMatches(in: raw, range: range, withTemplate: "\"text\":\"***\"")
    }

    /// Switch states that change how a task runs, for the console header.
    static var switches: String {
        [
            "mark=\(MarkChoice.enabled)",
            "ocr=\(VisionTools.anchorsEnabled)",
            "reflectSlim=\(ReflectChoice.enabled)",
            "proactive=\(ProactiveChoice.enabled)",
            "memory=\(SessionMemory.enabled)",
            "experience=\(ExperienceStore.enabled) lessons=\(ExperienceStore.entries.count)",
            "sensitiveGate=\(SensitiveGate.enabled)",
            "bringBack=\(BringBack.enabled())",
            "version=\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))",
        ].joined(separator: " ")
    }

    static var export: String {
        var parts = ["SkyDive dev log", switches, ""] + stored
        let report = lastReport
        if !report.isEmpty { parts += ["", "--- last report ---", report] }
        return parts.joined(separator: "\n")
    }

    /// File name for an exported log: skydive-log-YYYYMMDD-HHmmss.txt
    static func exportFileName(at date: Date = Date()) -> String {
        lock.lock(); defer { lock.unlock() }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss"
        return "skydive-log-\(format.string(from: date)).txt"
    }

    /// Writes the export to a temporary .txt file and returns its URL for the
    /// system share sheet. A fresh file each time; stale copies are pruned.
    static func exportFile() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(exportFileName())
        guard let data = export.data(using: .utf8) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            pruneExports(keeping: url)
            return url
        } catch {
            return nil
        }
    }

    private static func pruneExports(keeping current: URL) {
        let dir = FileManager.default.temporaryDirectory
        let old = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let logs = old.filter { $0.lastPathComponent.hasPrefix("skydive-log-") && $0.pathExtension == "txt" && $0 != current }
            .sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >
                      ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for url in logs.dropFirst(2) { try? FileManager.default.removeItem(at: url) }
    }

    /// Sensitive values are replaced with *** before a line is stored.
    /// Patterns follow Freefall's redact.py: common key prefixes, Bearer and
    /// other auth schemes, and URL credentials (proto://user:pass@host).
    private static func redact(_ text: String) -> String {
        var out = text
        // URL credentials: scheme://user:password@host -> scheme://***@host
        if let regex = try? NSRegularExpression(pattern: "(://)([^/\\s@]+)@") {
            let range = NSRange(out.startIndex..<out.endIndex, in: out)
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1***@")
        }
        for marker in ["sk-", "sk_", "AIza", "gsk_", "Bearer ", "Token ", "ApiKey ", "API-Key ", "Basic ", "x-api-key: ", "X-Api-Key: "] {
            var offset = 0
            while offset < out.count {
                guard let start = out.index(out.startIndex, offsetBy: offset, limitedBy: out.endIndex),
                      let range = out.range(of: marker, range: start..<out.endIndex) else { break }
                let tail = out[range.upperBound...]
                let secret = tail.prefix { !$0.isWhitespace && $0 != "\"" && $0 != "'" && $0 != "," }
                if secret.count >= 8 {
                    let next = out.distance(from: out.startIndex, to: range.upperBound) + secret.count
                    out.replaceSubrange(range.upperBound..<out.index(range.upperBound, offsetBy: secret.count), with: "***")
                    // Continue after the replacement, using a fresh index.
                    offset = next - secret.count + 3
                } else {
                    // A short lookalike ("sk-" in prose) must not stop later
                    // real keys in the same line from being redacted.
                    offset = out.distance(from: out.startIndex, to: range.upperBound)
                }
            }
        }
        return out
    }
}

/// Hidden console: tap the version line in Settings five times.
struct DevConsole: View {
    @Environment(\.dismiss) private var dismiss
    @State private var lines = DevLog.stored
    @State private var report = DevLog.lastReport
    @State private var query = ""
    @State private var copied = false
    @State private var exported: ExportItem?

    private var shown: [String] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return lines }
        return lines.filter { $0.localizedCaseInsensitiveContains(text) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section(L.t("Switches", "开关状态")) {
                    Text(DevLog.switches).font(.footnote.monospaced()).textSelection(.enabled)
                }
                if !report.isEmpty {
                    Section(L.t("Last report", "上次报告")) {
                        Text(report).font(.caption.monospaced()).textSelection(.enabled)
                        Button(copied ? L.t("Copied", "已复制") : L.t("Copy report", "复制报告")) {
                            UIPasteboard.general.string = report
                            copied = true
                        }
                    }
                }
                Section(L.t("Task log", "任务日志") + " (\(shown.count)/\(lines.count))") {
                    if shown.isEmpty {
                        Text(query.isEmpty ? L.t("No log yet. Run a task first.", "暂无日志，先跑一次任务。")
                                           : L.t("No lines match.", "没有匹配的日志。"))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .searchable(text: $query, prompt: L.t("Filter log", "筛选日志"))
            .navigationTitle(L.t("Developer console", "开发者控制台"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L.t("Close", "关闭")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button(L.t("Export", "导出")) { if let url = DevLog.exportFile() { exported = ExportItem(url: url) } }
                            .accessibilityLabel(L.t("Export log", "导出日志"))
                            .accessibilityIdentifier("devlog.export")
                        Button(copied ? L.t("Copied", "已复制") : L.t("Copy all", "复制全部")) {
                            UIPasteboard.general.string = DevLog.export
                            copied = true
                        }
                        Button(L.t("Clear", "清空"), role: .destructive) {
                            DevLog.clear()
                            DevLog.lastReport = ""
                            lines = []
                            report = ""
                        }
                    }
                }
            }
            .onAppear {
                lines = DevLog.stored
                report = DevLog.lastReport
            }
            .sheet(item: $exported) { item in
                ActivityShare(items: [item.url])
                    .presentationDetents([.medium, .large])
            }
        }
    }
}

/// Presents the system share sheet (save to Files, AirDrop, Messages…) for an
/// exported file. Uses a plain UIActivityViewController wrapper.
struct ActivityShare: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}
