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

    static func add(_ line: String) {
        var lines = stored
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        lines.append("[\(stamp)] " + redact(String(line.prefix(300))))
        stored = Array(lines.suffix(cap))
    }

    static var stored: [String] {
        get { UserDefaults.standard.stringArray(forKey: key) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    /// Switch states that change how a task runs, for the console header.
    static var switches: String {
        [
            "mark=\(MarkChoice.enabled)",
            "ocr=\(VisionTools.anchorsEnabled)",
            "reflectSlim=\(ReflectChoice.enabled)",
            "proactive=\(ProactiveChoice.enabled)",
            "memory=\(SessionMemory.enabled)",
            "sensitiveGate=\(UserDefaults.standard.bool(forKey: "flight.sensitiveGate"))",
            "bringBack=\(BringBack.enabled())",
            "version=\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))",
        ].joined(separator: " ")
    }

    static var export: String {
        (["SkyDive dev log", switches, ""] + stored).joined(separator: "\n")
    }

    private static func redact(_ text: String) -> String {
        // Bearer tokens and sk- style keys never reach the log.
        var out = text
        for marker in ["sk-", "Bearer "] {
            while let range = out.range(of: marker) {
                let tail = out[range.upperBound...]
                let secret = tail.prefix { !$0.isWhitespace && $0 != "\"" && $0 != "'" }
                guard secret.count >= 8 else { break }
                out.replaceSubrange(range.upperBound..<out.index(range.upperBound, offsetBy: secret.count), with: "***")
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
