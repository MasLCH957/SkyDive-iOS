import SwiftUI

struct Suggestion: Identifiable {
    let words: String
    let icon: String
    let hue: FlightHue
    var id: String { words }
    static var all: [Suggestion] { [
        Suggestion(words: L.t("Play a cooking video on YouTube", "在 YouTube 播放一个做菜视频"), icon: "play.fill", hue: .rose),
        Suggestion(words: L.t("Text Sam that I’m ten minutes late", "发消息告诉 Sam 我晚到十分钟"), icon: "message.fill", hue: .mint),
        Suggestion(words: L.t("Find a coffee shop open near me", "找一家附近开着的咖啡店"), icon: "map.fill", hue: .sky),
        Suggestion(words: L.t("Multiply 47 by 29 in Calculator", "用计算器算 47 乘 29"), icon: "plus.forwardslash.minus", hue: .lilac),
    ] }
}

struct HelpPage: View {
    let close: () -> Void
    var body: some View {
        FlightPage(title: L.key("How it works", "使用方法"), close: close) {
            FlightSection(title: L.key("A call in three steps", "一次通话分三步")) {
                HelpStep(number: 1, title: L.key("Start", "开始"), words: L.key("Tap Start Skydive, turn on the microphone and share your entire screen.", "点按开始 SkyDive，打开麦克风并共享整个屏幕。"))
                HelpStep(number: 2, title: L.key("Talk", "说话"), words: L.key("When the Home Screen appears, say what you want. Skydive opens apps, taps and types while you watch.", "回到主屏幕后，说出你想要什么。SkyDive 会打开应用、点按和输入，你在一旁看着即可。"))
                HelpStep(number: 3, title: L.key("Answer or stop", "回答或停止"), words: L.key("If Skydive asks you something, speak, reply to its notification or come back here. To end the call, tap the sharing indicator at the top of the screen or Stop Skydive. It also ends after 2 minutes without a request.", "如果 SkyDive 问你问题，直接说话、回复它的通知或回到这里。要结束通话，点按屏幕顶部的共享指示器或停止 SkyDive。2 分钟没有新请求时也会自动结束。"))
            }
            FlightSection(title: L.key("Try saying", "试着这样说")) {
                ForEach(Suggestion.all) { idea in
                    FlightRow(title: "“\(idea.words)”", icon: idea.icon, hue: idea.hue)
                }
            }
            FlightSection(title: L.key("Good to know", "值得知道")) {
                HelpTopic(title: L.key("Action button", "操作按钮"), icon: "button.programmable", hue: .mint, words: LocalizedStringKey(ActionButton.steps))
                HelpTopic(title: L.key("What OpenAI receives", "OpenAI 会收到什么"), icon: "eye.fill", hue: .lilac,
                    words: L.key("Your entire screen and your voice during a call, including app switches and notifications. Skydive can also control this iPhone until the call ends. Keep sensitive information offscreen.", "通话期间的整个屏幕和你的声音，包括切换应用和通知。通话结束前 SkyDive 还能控制这台 iPhone。请勿让敏感信息出现在屏幕上。"))
                HelpTopic(title: L.key("Pairing", "配对"), icon: "link", hue: .sky,
                    words: L.key("On trusted Wi-Fi, tap Pair this iPhone and allow Local Network. In Settings → Privacy & Security → Developer Mode, select SkyDive. If Developer Mode isn’t listed, wait 10 seconds while SkyDive is pairing and reopen Settings. If you need to turn it on, restart, confirm after unlocking and pair again.", "在可信 Wi-Fi 下，点按配对这台 iPhone 并允许本地网络。在设置 → 隐私与安全性 → 开发者模式中选择 SkyDive。如果没有开发者模式这一项，在 SkyDive 配对时等 10 秒再重新打开设置。如需开启它，重启后解锁确认，再重新配对。"))
                HelpTopic(title: L.key("The one-time download", "一次性下载"), icon: "arrow.down", hue: .mint,
                    words: L.key("If iOS needs Apple’s control files, SkyDive downloads 20.5 MB and installs them. Keep the app open until it finishes. Speak replies also gets its voice once, 28 MB.", "如果 iOS 需要 Apple 的控制文件，SkyDive 会下载 20.5 MB 并安装。完成前请保持应用打开。语音播报也会一次性下载 28 MB 的语音。"))
                HelpTopic(title: L.key("Signing in", "登录"), icon: "person.fill", hue: .rose,
                    words: L.key("Tap Connect ChatGPT once the controls are verified. Safari may show Codex, because this independent app uses an experimental sign-in. No Skydive in your plan? Tap Use your own API instead and add any OpenAI-compatible endpoint.", "控制验证通过后点按连接 ChatGPT。Safari 可能显示 Codex，因为这个独立应用使用实验性登录。你的套餐没有 Skydive？点按改用自己的 API，添加任意 OpenAI 兼容端点。"))
                HelpTopic(title: L.key("Your own VPN", "你自己的 VPN"), icon: "lock.shield.fill", hue: .lilac,
                    words: L.key("iOS runs one VPN at a time, so SkyDive Local replaces yours during a call. Reconnect yours afterward if needed. If your VPN app can return 10.7.0.1 to this iPhone, SkyDive uses it instead and leaves it connected. Clash, sing-box and Surge support this. Fix a problem has the setting.", "iOS 同一时间只能运行一个 VPN，所以通话期间 SkyDive Local 会替代你的 VPN。之后如需可重新连接。如果你的 VPN 应用能把 10.7.0.1 回送到这台 iPhone，SkyDive 会改用它并保持连接。Clash、sing-box 和 Surge 支持这种方式。相关设置在解决问题里。"))
                HelpTopic(title: L.key("Cellular data", "蜂窝数据"), icon: "cellularbars", hue: .sky,
                    words: L.key("iOS opens controls on Wi-Fi or in Airplane Mode, not on cellular alone. When asked, turn on Airplane Mode for a moment, then turn it off again. The call keeps working on cellular.", "iOS 只在 Wi-Fi 或飞行模式下开启控制，纯蜂窝网络不行。按提示短暂打开飞行模式，再关掉。通话在蜂窝网络下可继续。"))
            }
            FlightSection(footer: L.key("Every problem shows a code such as MD-31. Tap Details for steps and a report you can share.", "每个问题都有 MD-31 这类代码。点按详情查看步骤和可分享的报告。")) {
                Link(destination: FlightFault.guide) {
                    FlightRow(title: L.key("Fix a problem", "解决问题"), note: L.key("Open the troubleshooting guide", "打开故障排查指南"), icon: "wrench.and.screwdriver.fill", hue: .mint) {
                        RowArrow(leaves: true)
                    }
                }
                .buttonStyle(RowButton())
            }
        }
    }
}

private struct HelpStep: View {
    let number: Int
    let title: LocalizedStringKey
    let words: LocalizedStringKey
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(FlightPalette.ink, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(words).font(.subheadline).foregroundStyle(FlightPalette.detail).lineSpacing(2)
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 15).padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

private struct HelpTopic: View {
    let title: LocalizedStringKey
    let icon: String
    let hue: FlightHue
    let words: LocalizedStringKey
    var body: some View {
        DisclosureGroup { Text(words) } label: { FlightRow(title: title, icon: icon, hue: hue) }
            .disclosureGroupStyle(FlightDisclosure())
    }
}
