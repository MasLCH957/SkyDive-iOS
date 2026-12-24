import SwiftUI
import UIKit

/// The numbered steps for one failure.
struct FaultSteps: View {
    let fault: FlightFault
    var body: some View {
        if !fault.steps.isEmpty {
            VStack(alignment: .leading, spacing: 13) {
                ForEach(Array(fault.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 11) {
                        Text("\(index + 1)")
                            .font(.footnote.weight(.bold).monospacedDigit())
                            .foregroundStyle(FlightPalette.action)
                            .frame(minWidth: 12, alignment: .trailing)
                            .accessibilityHidden(true)
                        Text(step).font(.subheadline).foregroundStyle(FlightPalette.ink)
                            .lineSpacing(2).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(L.t("Step \(index + 1). \(step)", "第 \(index + 1) 步。\(step)"))
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 17)
            .flightCard()
            .frame(maxWidth: 380)
            .accessibilityIdentifier("flight.fault.steps")
        }
    }
}

/// Opens the report. The code stays visible so it can be read out or searched.
struct FaultDetailsButton: View {
    let fault: FlightFault
    let report: String
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 6) {
                Text(L.t("Details", "详情"))
                Text(fault.label).font(.footnote.weight(.semibold).monospaced())
                    .foregroundStyle(FlightPalette.detail)
            }
        }
        .buttonStyle(FlightTextButton())
        .accessibilityLabel(L.t("Details, code \(fault.label)", "详情，代码 \(fault.label)"))
        .accessibilityIdentifier("flight.fault.details")
        .sheet(isPresented: $showing) { FaultSheet(fault: fault, report: report) }
    }
}

struct FaultSheet: View {
    let fault: FlightFault
    let report: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    var body: some View {
        FlightPage(title: "\(fault.label)", id: "flight.fault.done", close: { dismiss() }) {
            VStack(alignment: .leading, spacing: 6) {
                Text(fault.title).font(.title2.weight(.bold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                Text(fault.message).font(.body).foregroundStyle(FlightPalette.detail).lineSpacing(2)
            }
            .padding(.horizontal, 6)
            FlightSection {
                Link(destination: fault.link) {
                    FlightRow(title: L.key("How to fix \(fault.label)", "如何解决 \(fault.label)"), note: L.key("Open the troubleshooting guide", "打开故障排查指南"), icon: "book.fill", hue: .sky) {
                        RowArrow(leaves: true)
                    }
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.fault.guide")
            }
            FlightSection(title: L.key("Report", "报告"),
                footer: L.key("Setup steps, simple counts, sound levels, screen sizes, iPhone model and iOS version only. No names, addresses, account details or screen contents. Nothing is sent unless you share it.", "仅包含设置步骤、简单计数、音量、屏幕尺寸、iPhone 型号和 iOS 版本。不含姓名、地址、账号详情或屏幕内容。除非你分享，否则不会发送任何内容。")) {
                ScrollView(.horizontal) {
                    Text(verbatim: report).font(.caption.monospaced()).lineSpacing(3).textSelection(.enabled).padding(16)
                        .accessibilityIdentifier("flight.fault.report")
                }
                .scrollIndicators(.visible)
            }
        } bottom: {
            // Always in view, also on a short screen.
            HStack(spacing: 12) {
                Button {
                    UIPasteboard.general.string = report
                    copied = true
                } label: {
                    let symbol = copied ? "checkmark" : "doc.on.doc"
                    ViewThatFits(in: .horizontal) {
                        Label(copied ? L.t("Copied", "已复制") : L.t("Copy report", "复制报告"), systemImage: symbol)
                        Label(copied ? L.t("Copied", "已复制") : L.t("Copy", "复制"), systemImage: symbol)
                    }
                    .lineLimit(1)
                }
                .buttonStyle(FlightButton())
                .accessibilityLabel(copied ? L.t("Copied", "已复制") : L.t("Copy report", "复制报告")).accessibilityIdentifier("flight.fault.copy")
                ShareLink(item: report) { Label(L.t("Share", "分享"), systemImage: "square.and.arrow.up").lineLimit(1) }
                    .buttonStyle(FlightButton(.quiet)).accessibilityIdentifier("flight.fault.share")
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
        }
        .presentationDetents([.large])
    }
}

@MainActor enum AppSettings {
    static func open() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
    static func notifications() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
    }
}
