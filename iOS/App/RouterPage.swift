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
        FlightPage(title: "Your API", id: "router.done", close: close) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your own API").font(.title.weight(.bold)).tracking(-0.8).accessibilityAddTraits(.isHeader)
                Text("No ChatGPT plan needed. Any OpenAI-compatible endpoint — DeepSeek, OpenAI, OpenRouter or your own — with your key. iOS hears you.")
                    .foregroundStyle(FlightPalette.detail).lineSpacing(3)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
            FlightSection {
                FlightRow(title: "Pay as you go", note: "Billed by your provider to your own key", icon: "creditcard.fill", hue: .mint)
                FlightRow(title: "What is shared", note: "iOS hears you. Your provider sees the screen", icon: "eye.fill", hue: .lilac)
                FlightRow(title: "Model needed", note: "Must support image input and tool calls", icon: "photo.fill", hue: .sky)
            }
        } bottom: {
            VStack(spacing: 6) {
                if let trouble {
                    Text(trouble).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.bottom, 4)
                        .accessibilityIdentifier("router.trouble")
                }
                Button("Paste API key", action: add).buttonStyle(FlightButton()).accessibilityIdentifier("router.connect")
                Button(checking ? "Checking…" : "Copy your key first, then tap above", action: add).buttonStyle(FlightTextButton()).disabled(checking)
                    .accessibilityIdentifier("router.paste")
            }
            .frame(maxWidth: 370).frame(maxWidth: .infinity).padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 6)
        }
    }
    private func add() {
        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty, !key.contains(where: { $0.isWhitespace }) else {
            trouble = "Copy your API key first, then tap above."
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
