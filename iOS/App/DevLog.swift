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

    static func add(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        var lines = stored
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        lines.append("[\(stamp)] " + redact(String(line.prefix(300))))
        stored = Array(lines.suffix(cap))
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
            "sensitiveGate=\(SensitiveGate.enabled)",
            "bringBack=\(BringBack.enabled())",
            "version=\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))",
        ].joined(separator: " ")
    }

    static var export: String {
        (["SkyDive dev log", switches, ""] + stored).joined(separator: "\n")
    }

    private static func redact(_ text: String) -> String {
        // Keys and bearer tokens never reach the log.
        var out = text
        for marker in ["sk-", "sk_", "AIza", "gsk_", "Bearer "] {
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
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                Section(L.t("Switches", "开关状态")) {
                    Text(DevLog.switches).font(.footnote.monospaced()).textSelection(.enabled)
                }
                Section(L.t("Task log", "任务日志")) {
                    if lines.isEmpty {
                        Text(L.t("No log yet. Run a task first.", "暂无日志，先跑一次任务。"))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle(L.t("Developer console", "开发者控制台"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L.t("Close", "关闭")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button(copied ? L.t("Copied", "已复制") : L.t("Copy all", "复制全部")) {
                            UIPasteboard.general.string = DevLog.export
                            copied = true
                        }
                        Button(L.t("Clear", "清空"), role: .destructive) {
                            DevLog.clear()
                            lines = []
                        }
                    }
                }
            }
            .onAppear { lines = DevLog.stored }
        }
    }
}
