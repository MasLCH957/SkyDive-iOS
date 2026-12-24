import SwiftUI
import UIKit

/// The second way in: any OpenAI-compatible API, with iOS speech recognition.
struct RouterPage: View {
    let connect: () -> Void
    /// Says what was wrong with the key, or nothing once it is saved.
    let paste: (String) async -> String?
    let close: () -> Void
    @State private var trouble: String?
    @State private var checking = false

    var body: some View {
        FlightPage(title: L.key("Your API", "你的 API"), id: "router.done", close: close) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.t("Your own API", "你自己的 API")).font(.title.weight(.bold)).tracking(-0.8).accessibilityAddTraits(.isHeader)
                Text(L.t("No ChatGPT plan needed. Any OpenAI-compatible endpoint — DeepSeek, OpenAI, OpenRouter or your own — with your key. iOS hears you.", "无需 ChatGPT 套餐。用你的密钥连接任意 OpenAI 兼容端点——DeepSeek、OpenAI、OpenRouter 或你自己的服务。iOS 负责听你说话。"))
                    .foregroundStyle(FlightPalette.detail).lineSpacing(3)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
            FlightSection {
                FlightRow(title: L.key("Pay as you go", "按量付费"), note: L.key("Billed by your provider to your own key", "由提供商按你的密钥计费"), icon: "creditcard.fill", hue: .mint)
                FlightRow(title: L.key("What is shared", "共享什么"), note: L.key("iOS hears you. Your provider sees the screen", "iOS 听你说话，你的提供商看屏幕"), icon: "eye.fill", hue: .lilac)
                FlightRow(title: L.key("Model needed", "模型要求"), note: L.key("Must support image input and tool calls", "必须支持图片输入和工具调用"), icon: "photo.fill", hue: .sky)
            }
        } bottom: {
            VStack(spacing: 6) {
                if let trouble {
                    Text(trouble).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.bottom, 4)
                        .accessibilityIdentifier("router.trouble")
                }
                Button(L.t("Paste API key", "粘贴 API 密钥"), action: add).buttonStyle(FlightButton()).accessibilityIdentifier("router.connect")
                Button(checking ? L.t("Checking…", "检查中…") : L.t("Copy your key first, then tap above", "先复制密钥，再点按上方按钮"), action: add).buttonStyle(FlightTextButton()).disabled(checking)
                    .accessibilityIdentifier("router.paste")
            }
            .frame(maxWidth: 370).frame(maxWidth: .infinity).padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 6)
        }
    }
    private func add() {
        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty, !key.contains(where: { $0.isWhitespace }) else {
            trouble = L.t("Copy your API key first, then tap above.", "请先复制 API 密钥，再点按上方按钮。")
            return
        }
        checking = true
        trouble = nil
        Task {
            trouble = await paste(key)
            checking = false
        }
    }
}
