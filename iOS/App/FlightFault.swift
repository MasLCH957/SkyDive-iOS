import Foundation

/// A failure the owner can act on. The code is stable: it appears on screen, in
/// the copied report and in Docs/Troubleshooting.md. Never reuse a number.
struct FlightFault: Error, Equatable, Sendable {
    enum Fix: Equatable, Sendable { case retry, pair, prepare, appSettings, signIn, none }
    let code: Int
    let title: String
    /// What happened, in one or two sentences.
    let message: String
    /// What to do, in order. Shown as a numbered list.
    var steps: [String] = []
    var fix: Fix = .retry
    /// Fixed words and numbers for the report. Never device or account text.
    var trace: String? = nil

    var label: String { "MD-\(code)" }
    /// Often gone a moment later, so setup tries again by itself first. Nothing
    /// here needs the owner, repeats an input or writes to iOS without a check.
    var passes: Bool { [21, 22, 31, 35, 36, 37, 39, 42, 44, 45, 46, 49, 51, 60, 61, 64].contains(code) }
    /// Waits for something the owner does elsewhere. Coming back is the retry.
    var awaitsReturn: Bool { [38, 40, 41, 52, 61].contains(code) }
    func traced(_ text: String) -> Self {
        var copy = self
        copy.trace = text
        return copy
    }
    static func == (a: Self, b: Self) -> Bool { a.code == b.code }
}
extension FlightFault: LocalizedError { var errorDescription: String? { message } }

extension FlightFault {
    // MARK: 10–19 Pairing
    static var localNetwork: Self { Self(code: 10, title: L.t("Allow Local Network", "允许本地网络"),
        message: L.t("iOS blocked SkyDive from finding this iPhone.", "iOS 阻止了 SkyDive 查找这台 iPhone。"),
        steps: [L.t("Tap Open Settings and turn on Local Network.", "点按打开设置，开启本地网络。"),
                L.t("If it’s missing, open Settings → Privacy & Security → Local Network and turn on SkyDive.", "如果没有这一项，打开设置 → 隐私与安全性 → 本地网络，开启 SkyDive。"),
                L.t("Come back and try again.", "回到这里重试。")], fix: .appSettings) }
    static var pairWiFi: Self { Self(code: 11, title: L.t("Join Wi-Fi to pair", "连接 Wi-Fi 进行配对"),
        message: L.t("iOS only pairs over Wi-Fi. The network doesn’t need internet access.", "iOS 只通过 Wi-Fi 配对，该网络不需要能访问互联网。"),
        steps: [L.t("Turn off Airplane Mode and join a Wi-Fi network you trust.", "关闭飞行模式，加入你信任的 Wi-Fi 网络。"),
                L.t("If you’re away from Wi-Fi, another phone’s hotspot works.", "如果附近没有 Wi-Fi，可以用另一台手机的热点。"),
                L.t("Tap Pair again.", "点按重新配对。")], fix: .pair) }
    static var pairTimeout: Self { Self(code: 12, title: L.t("Pairing timed out", "配对超时"),
        message: L.t("iOS didn’t get a confirmation before SkyDive had to stop waiting.", "SkyDive 等待结束前，iOS 没有收到确认。"),
        steps: [L.t("Tap Pair again, then go straight to Settings → Privacy & Security → Developer Mode.", "点按重新配对，然后直接前往设置 → 隐私与安全性 → 开发者模式。"),
                L.t("If Developer Mode isn’t listed, wait 10 seconds, close Settings from the app switcher and open it again. It can appear while SkyDive is waiting to pair.", "如果没有开发者模式这一项，等 10 秒，在应用切换器中关闭设置再重新打开。它可能在 SkyDive 等待配对时出现。"),
                L.t("Turn on Developer Mode if it’s off. After the restart, unlock, confirm and pair again.", "如果开发者模式未开启，请开启它。重启后解锁确认，再重新配对。"),
                L.t("Choose SkyDive and approve.", "选择 SkyDive 并批准。")], fix: .pair) }
    static var pairDeclined: Self { Self(code: 13, title: L.t("Pairing didn’t finish", "配对未完成"),
        message: L.t("iOS opened the connection but didn’t confirm the pairing.", "iOS 打开了连接，但没有确认配对。"),
        steps: [L.t("Tap Pair again and choose SkyDive in Developer Mode.", "点按重新配对，并在开发者模式中选择 SkyDive。"),
                L.t("If it fails twice, restart your iPhone.", "如果失败两次，请重启 iPhone。")], fix: .pair) }
    static var pairLocked: Self { Self(code: 14, title: L.t("Keep your iPhone unlocked", "保持 iPhone 解锁"),
        message: L.t("The phone locked before pairing finished.", "配对完成前手机锁定了。"),
        steps: [L.t("Unlock your iPhone and tap Pair again.", "解锁 iPhone，点按重新配对。")], fix: .pair) }
    static var pairSaved: Self { Self(code: 15, title: L.t("Pair this iPhone again", "重新配对这台 iPhone"),
        message: L.t("SkyDive couldn’t read its saved pairing.", "SkyDive 无法读取已保存的配对。"),
        steps: [L.t("Unlock your iPhone and tap Pair again.", "解锁 iPhone，点按重新配对。")], fix: .pair) }
    static var pairSetup: Self { Self(code: 16, title: L.t("Couldn’t start pairing", "无法开始配对"),
        message: L.t("SkyDive couldn’t open its pairing service.", "SkyDive 无法打开配对服务。"),
        steps: [L.t("Close SkyDive from the app switcher and open it again.", "在应用切换器中关闭 SkyDive，再重新打开。"),
                L.t("Tap Pair again. If it still fails, restart your iPhone.", "点按重新配对。如果仍失败，请重启 iPhone。")], fix: .pair) }

    // MARK: 20–29 Local VPN
    static var vpnPermission: Self { Self(code: 20, title: L.t("Allow the local VPN", "允许本地 VPN"),
        message: L.t("iOS needs your approval to add SkyDive Local. It only connects this iPhone to itself.", "iOS 需要你批准添加 SkyDive Local。它只把这台 iPhone 连接到自身。"),
        steps: [L.t("Tap Try again, then Allow, and enter your passcode.", "点按重试，再点按允许，并输入锁屏密码。"),
                L.t("On a work or school iPhone, an administrator may block VPNs.", "在工作或学校配发的 iPhone 上，管理员可能禁用了 VPN。")]) }
    static var vpnStart: Self { Self(code: 21, title: L.t("Open LocalDevVPN first", "先打开 LocalDevVPN"),
        message: L.t("This build has no built-in tunnel. It needs an external local VPN returning 10.7.0.1 to this iPhone.", "此版本没有内置隧道，需要一个把 10.7.0.1 回送到这台 iPhone 的外部本地 VPN。"),
        steps: [L.t("Open LocalDevVPN and tap Connect (Device IP 10.7.0.1).", "打开 LocalDevVPN，点按连接（设备 IP 10.7.0.1）。"),
                L.t("Come back to SkyDive and tap Try again.", "回到 SkyDive，点按重试。"),
                L.t("If another VPN is connected instead, disconnect it first.", "如果连接的是其他 VPN，请先断开它。")]) }
    static var vpnLost: Self { Self(code: 22, title: L.t("The local VPN stopped", "本地 VPN 已停止"),
        message: L.t("Something turned off SkyDive Local while it was in use. That’s usually another VPN reconnecting.", "使用期间有东西关闭了 SkyDive Local，通常是另一个 VPN 重新连接造成的。"),
        steps: [L.t("Turn off Connect On Demand for your other VPN, or disconnect it for now.", "关闭其他 VPN 的按需连接，或暂时断开它。"),
                L.t("Tap Try again.", "点按重试。")]) }
    static var vpnStop: Self { Self(code: 23, title: L.t("Turn off the local VPN", "关闭本地 VPN"),
        message: L.t("SkyDive couldn’t confirm that SkyDive Local is off.", "SkyDive 无法确认 SkyDive Local 已关闭。"),
        steps: [L.t("In Settings → General → VPN & Device Management → VPN, turn off SkyDive Local.", "在设置 → 通用 → VPN 与设备管理 → VPN 中关闭 SkyDive Local。"),
                L.t("Come back and try again.", "回到这里重试。")]) }

    // MARK: 30–39 Opening controls
    static var cellular: Self { Self(code: 30, title: L.t("Start once without cellular", "先在无蜂窝网络时启动一次"),
        message: L.t("iOS refuses new control connections while cellular is the only network.", "只有蜂窝网络时，iOS 会拒绝新的控制连接。"),
        steps: [L.t("Join Wi-Fi, or turn on Airplane Mode in Control Center.", "加入 Wi-Fi，或在控制中心打开飞行模式。"),
                L.t("Tap Try again and wait for SkyDive to connect.", "点按重试，等待 SkyDive 连接。"),
                L.t("Turn cellular back on when asked. The session keeps working.", "按提示重新打开蜂窝网络，会话会继续工作。")]) }
    static var notFound: Self { Self(code: 31, title: L.t("Restart to bring back controls", "重启以恢复控制服务"),
        message: L.t("iOS isn’t running the service that lets SkyDive tap and type. A restart usually fixes that.", "iOS 没有运行让 SkyDive 点按和输入的控制服务。重启通常能恢复。"),
        steps: [L.t("Restart your iPhone and unlock it.", "重启 iPhone 并解锁。"),
                L.t("Join Wi-Fi, then try again in SkyDive.", "加入 Wi-Fi，然后在 SkyDive 中重试。"),
                L.t("Still stuck? Turn Developer Mode off and on in Settings → Privacy & Security.", "仍不行？在设置 → 隐私与安全性中关闭再开启开发者模式。")]) }
    static var notFoundOffline: Self { Self(code: 31, title: L.t("Join Wi-Fi and try again", "加入 Wi-Fi 后重试"),
        message: L.t("Without Wi-Fi, iOS may not run the service that lets SkyDive tap and type.", "没有 Wi-Fi 时，iOS 可能不会运行 SkyDive 所需的控制服务。"),
        steps: [L.t("Join a Wi-Fi network. It doesn’t need internet access, and another phone’s hotspot works.", "加入任意 Wi-Fi。无需联网，其他手机的热点也可以。"),
                L.t("Tap Try again.", "点按重试。"),
                L.t("Still stuck? Restart your iPhone, unlock it and try again.", "仍不行？重启 iPhone，解锁后重试。")]) }
    static var notFoundThroughVPN: Self { Self(code: 31, title: L.t("Turn off your other VPN", "关闭其他 VPN"),
        message: L.t("SkyDive went through your VPN and didn’t find iOS’s control service there.", "SkyDive 经过你的 VPN 后，没有找到 iOS 的控制服务。"),
        steps: [L.t("Turn it off in its own app, and Connect On Demand too.", "在其应用中关闭，并关闭按需连接。"),
                L.t("Tap Try again. SkyDive then uses its own local VPN.", "点按重试，SkyDive 会使用自己的本地 VPN。"),
                L.t("Still stuck? Restart your iPhone, unlock it and try again.", "仍不行？重启 iPhone，解锁后重试。")]) }
    static var notFoundAfterRestart: Self { Self(code: 31, title: L.t("Reset Developer Mode", "重置开发者模式"),
        message: L.t("The restart didn’t bring back the iOS service that lets SkyDive tap and type.", "重启没有恢复 iOS 的控制服务。"),
        steps: [L.t("Turn it off in Settings → Privacy & Security → Developer Mode. Your iPhone restarts.", "在设置 → 隐私与安全性 → 开发者模式中关闭，iPhone 会重启。"),
                L.t("Turn it on there again. After the second restart, unlock and tap Turn On.", "再次开启。第二次重启后解锁并点按开启。"),
                L.t("Turn off other VPNs and ad blockers, then try again.", "关闭其他 VPN 和广告拦截应用后重试。"),
                L.t("Still stuck? Tap Details and send the report.", "仍不行？点按详情并发送报告。")]) }
    static var occupied: Self { Self(code: 32, title: L.t("Another VPN is answering", "另一个 VPN 在响应"),
        message: L.t("Something else replied at the address SkyDive uses to reach this iPhone.", "SkyDive 连接这台 iPhone 的地址上，有其他东西在响应。"),
        steps: [L.t("Disconnect other VPN, proxy and ad-blocking apps.", "断开其他 VPN、代理和广告拦截应用。"),
                L.t("Tap Try again. If it still happens, restart your iPhone.", "点按重试。如果仍如此，请重启 iPhone。")]) }
    static var pairingRejected: Self { Self(code: 33, title: L.t("Pair this iPhone again", "重新配对这台 iPhone"),
        message: L.t("iOS no longer recognizes this pairing. That happens after a passcode change, a reset or removing SkyDive in Developer Mode.", "iOS 不再认这个配对。更改锁屏密码、重置或在开发者模式中移除 SkyDive 后会这样。"),
        steps: [L.t("Join Wi-Fi and tap Pair again.", "加入 Wi-Fi，点按重新配对。"),
                L.t("Choose SkyDive in Settings → Privacy & Security → Developer Mode.", "在设置 → 隐私与安全性 → 开发者模式中选择 SkyDive。")], fix: .pair) }
    static var identity: Self { Self(code: 34, title: L.t("That wasn’t this iPhone", "响应的不是这台 iPhone"),
        message: L.t("The device that answered couldn’t prove it’s the iPhone you paired. SkyDive stopped before sending anything.", "响应的设备无法证明它就是你配对的 iPhone。SkyDive 在发送任何内容前已停止。"),
        steps: [L.t("Disconnect other VPNs and try again.", "断开其他 VPN 后重试。"),
                L.t("If you restored or replaced this iPhone, pair it again.", "如果你恢复或更换了这台 iPhone，请重新配对。")], fix: .pair) }
    static var verification: Self { Self(code: 35, title: L.t("The pairing check stalled", "配对检查卡住了"),
        message: L.t("iOS answered, then stopped before confirming the pairing.", "iOS 响应后，在确认配对前停住了。"),
        steps: [L.t("Keep the phone unlocked and tap Try again.", "保持手机解锁，点按重试。"),
                L.t("If it fails twice, restart your iPhone.", "如果失败两次，请重启 iPhone。"),
                L.t("Still stuck? Open Settings here and choose Pair again.", "还是卡住？在这里打开设置，选择重新配对。")]) }
    static var tunnel: Self { Self(code: 36, title: L.t("The control connection stalled", "控制连接卡住了"),
        message: L.t("iOS recognized this iPhone but didn’t finish opening its secure control connection. SkyDive already tried again.", "iOS 认出了这台 iPhone，但没有完成安全控制连接。SkyDive 已经重试过。"),
        steps: [L.t("Restart your iPhone, unlock it and try again.", "重启 iPhone，解锁后重试。"),
                L.t("Disconnect other VPNs.", "断开其他 VPN。"),
                L.t("If it continues, choose Pair again in Settings here.", "如果持续如此，在这里的设置中选择重新配对。")]) }
    static var services: Self { Self(code: 37, title: L.t("iOS controls didn’t respond", "iOS 控制服务无响应"),
        message: L.t("The secure connection opened, but iOS didn’t list its control services.", "安全连接已打开，但 iOS 没有列出控制服务。"),
        steps: [L.t("Wait a few seconds and tap Try again.", "等几秒，点按重试。"), L.t("If it fails twice, restart your iPhone.", "如果失败两次，请重启 iPhone。")]) }
    static var locked: Self { Self(code: 38, title: L.t("Unlock your iPhone", "解锁你的 iPhone"),
        message: L.t("iOS only opens controls while the phone is unlocked.", "iOS 只在手机解锁时开启控制。"),
        steps: [L.t("Unlock your iPhone and tap Try again.", "解锁 iPhone，点按重试。")]) }
    static var internalProblem: Self { Self(code: 39, title: L.t("Something went wrong in SkyDive", "SkyDive 内部出错"),
        message: L.t("The connection couldn’t start inside the app.", "连接无法在应用内启动。"),
        steps: [L.t("Close SkyDive from the app switcher and open it again.", "在应用切换器中关闭 SkyDive，再重新打开。"),
                L.t("If it keeps happening, tap Details and send the report.", "如果反复出现，点按详情并发送报告。")]) }

    // MARK: 40–59 Developer support
    static var developerMode: Self { Self(code: 40, title: L.t("Turn on Developer Mode", "开启开发者模式"),
        message: L.t("iOS only offers these controls while Developer Mode is on.", "iOS 只在开发者模式开启时提供这些控制。"),
        steps: [L.t("Open Settings → Privacy & Security → Developer Mode and turn it on.", "打开设置 → 隐私与安全性 → 开发者模式并开启它。"),
                L.t("Restart, unlock, tap Turn On and enter your passcode.", "重启、解锁，点按打开并输入锁屏密码。"),
                L.t("Come back and tap Try again.", "回到这里，点按重试。")]) }
    static var supportWiFi: Self { Self(code: 41, title: L.t("Join Wi-Fi", "加入 Wi-Fi"),
        message: L.t("Setup downloads 20.5 MB and needs Wi-Fi once. You can use cellular afterward.", "设置需要下载 20.5 MB，只需一次 Wi-Fi。之后可以用蜂窝网络。"),
        steps: [L.t("Join a Wi-Fi network with internet access.", "加入一个能访问互联网的 Wi-Fi 网络。"), L.t("Tap Try again.", "点按重试。")], fix: .prepare) }
    static var download: Self { Self(code: 42, title: L.t("The download didn’t finish", "下载未完成"),
        message: L.t("SkyDive couldn’t get Apple’s control files from GitHub or its backup, jsDelivr. Finished files are kept.", "SkyDive 无法从 GitHub 或其备用源 jsDelivr 获取 Apple 的控制文件。已下载的文件会保留。"),
        steps: [L.t("Check that this Wi-Fi has internet access.", "检查这个 Wi-Fi 能否访问互联网。"),
                L.t("If your network blocks both sites, connect your usual VPN and tap Try again. The download runs before the local VPN starts.", "如果你的网络屏蔽了这两个站点，连接你常用的 VPN 后点按重试。下载在本地 VPN 启动前进行。")],
        fix: .prepare) }
    static var storage: Self { Self(code: 43, title: L.t("Free up some space", "腾出一些空间"),
        message: L.t("SkyDive couldn’t save the control files. Setup needs about 60 MB.", "SkyDive 无法保存控制文件。设置需要约 60 MB。"),
        steps: [L.t("Check Settings → General → iPhone Storage.", "检查设置 → 通用 → iPhone 存储空间。"), L.t("Tap Try again.", "点按重试。")], fix: .prepare) }
    static var integrity: Self { Self(code: 44, title: L.t("The files didn’t match", "文件不匹配"),
        message: L.t("A downloaded file wasn’t the one SkyDive expects, so nothing was installed.", "下载的文件不是 SkyDive 预期的文件，因此没有安装任何内容。"),
        steps: [L.t("Tap Try again to download a fresh copy.", "点按重试，重新下载一份。"),
                L.t("If it repeats, try another network. Some networks replace downloads.", "如果反复出现，换一个网络。有些网络会替换下载内容。")], fix: .prepare) }
    static var request: Self { Self(code: 45, title: L.t("iOS didn’t give a signing request", "iOS 没有给出签名请求"),
        message: L.t("The phone stopped before SkyDive could ask Apple to approve the control files.", "在 SkyDive 请求 Apple 批准控制文件之前，手机停住了。"),
        steps: [L.t("Keep the phone unlocked and tap Try again.", "保持手机解锁，点按重试。"), L.t("If it fails twice, restart your iPhone.", "如果失败两次，请重启 iPhone。")], fix: .prepare) }
    static var apple: Self { Self(code: 46, title: L.t("Couldn’t reach Apple", "无法连接 Apple"),
        message: L.t("Apple has to approve the control files for this iPhone, and its signing server didn’t answer.", "Apple 需要批准这台 iPhone 的控制文件，但其签名服务器没有响应。"),
        steps: [L.t("Check that this Wi-Fi has internet access.", "检查这个 Wi-Fi 能否访问互联网。"),
                L.t("Turn off content filters or DNS blockers. They often block gs.apple.com.", "关闭内容过滤或 DNS 拦截，它们常会屏蔽 gs.apple.com。"),
                L.t("Tap Try again.", "点按重试。")], fix: .prepare) }
    static var denied: Self { Self(code: 47, title: L.t("Apple didn’t approve this version", "Apple 未批准此版本"),
        message: L.t("Apple’s signing server declined these control files for this iPhone.", "Apple 的签名服务器拒绝了这台 iPhone 的这些控制文件。"),
        steps: [L.t("Check TestFlight for a newer SkyDive.", "在 TestFlight 中查看是否有新版 SkyDive。"),
                L.t("If you’re on an iOS beta, support may arrive after Apple’s next release.", "如果你在用 iOS 测试版，支持可能要等 Apple 下次发布后才有。")], fix: .prepare) }
    static var install: Self { Self(code: 48, title: L.t("iOS didn’t install the controls", "iOS 没有安装控制文件"),
        message: L.t("Apple approved the files, but iOS didn’t confirm the installation. SkyDive won’t repeat it without checking first.", "Apple 已批准文件，但 iOS 没有确认安装。SkyDive 不会未经检查就重复安装。"),
        steps: [L.t("Tap Try again to check what’s installed.", "点按重试，检查已安装的内容。"), L.t("If it still isn’t ready, restart your iPhone and check once more.", "如果仍未就绪，重启 iPhone 再检查一次。")]) }
    static var settling: Self { Self(code: 49, title: L.t("iOS is still getting ready", "iOS 还在准备"),
        message: L.t("The controls are installed, and iOS hasn’t started them yet.", "控制文件已安装，iOS 还没有启动它们。"),
        steps: [L.t("Wait 30 seconds, then tap Try again.", "等 30 秒，再点按重试。"), L.t("If it takes longer, restart your iPhone.", "如果更久还没好，请重启 iPhone。")]) }
    static var existing: Self { Self(code: 50, title: L.t("Restart your iPhone", "重启你的 iPhone"),
        message: L.t("Apple’s control files are installed, but the controls aren’t running.", "Apple 的控制文件已安装，但控制服务没有运行。"),
        steps: [L.t("Restart your iPhone and unlock it.", "重启 iPhone 并解锁。"), L.t("Tap Try again.", "点按重试。"),
                L.t("If you use Xcode with this iPhone, connecting it once also updates the files.", "如果你用 Xcode 连接这台 iPhone，连接一次也会更新这些文件。")]) }
    static var inventory: Self { Self(code: 51, title: L.t("Couldn’t check what’s installed", "无法检查已安装内容"),
        message: L.t("iOS didn’t say whether the control files are already there, so SkyDive left everything alone.", "iOS 没有说明控制文件是否已在，因此 SkyDive 没有做任何改动。"),
        steps: [L.t("Keep the phone unlocked, stay on Wi-Fi and tap Try again.", "保持手机解锁和 Wi-Fi 连接，点按重试。"), L.t("If it fails twice, restart your iPhone.", "如果失败两次，请重启 iPhone。")]) }
    static var paused: Self { Self(code: 52, title: L.t("Setup paused", "设置已暂停"),
        message: L.t("SkyDive left the screen before setup finished.", "设置完成前 SkyDive 离开了屏幕。"),
        steps: [L.t("Keep SkyDive open and tap Try again. Finished downloads are kept.", "保持 SkyDive 打开，点按重试。已完成的下载会保留。")], fix: .prepare) }

    // MARK: 60–69 Screen and input
    static var foreground: Self { Self(code: 60, title: L.t("iOS isn’t sharing screen state", "iOS 未共享屏幕状态"),
        message: L.t("Controls opened, but iOS didn’t say which app is in front. Only one device can ask at a time.", "控制已开启，但 iOS 没有说明哪个应用在前台。同一时间只能有一个设备询问。"),
        steps: [L.t("Unplug this iPhone from your Mac, or close Xcode, Device Hub and Accessibility Inspector.", "拔掉这台 iPhone 与 Mac 的连接，或关闭 Xcode、Device Hub 和 Accessibility Inspector。"),
                L.t("Close other apps that control this iPhone.", "关闭其他控制这台 iPhone 的应用。"),
                L.t("Restart your iPhone if it still happens.", "如果仍如此，请重启 iPhone。")]) }
    static var panelOpen: Self { Self(code: 61, title: L.t("Come back to SkyDive", "回到 SkyDive"),
        message: L.t("A system panel stayed open, so setup stopped.", "一个系统面板一直开着，设置因此停止。"),
        steps: [L.t("Close the panel, keep SkyDive on screen and tap Try again.", "关闭面板，让 SkyDive 留在屏幕上，点按重试。")]) }
    static var networkChange: Self { Self(code: 62, title: L.t("The network didn’t change in time", "网络没有及时切换"),
        message: L.t("SkyDive was waiting for you to change Airplane Mode or Cellular Data.", "SkyDive 在等你切换飞行模式或蜂窝数据。"),
        steps: [L.t("Turn cellular back on if you still need it.", "如果还需要，重新打开蜂窝网络。"), L.t("Tap Try again when you’re ready.", "准备好后点按重试。")]) }
    static var home: Self { Self(code: 63, title: L.t("The Home Screen didn’t open", "主屏幕没有打开"),
        message: L.t("SkyDive couldn’t confirm a safe place to start.", "SkyDive 无法确认一个安全的起点。"),
        steps: [L.t("Keep the phone unlocked and upright, then start again.", "保持手机解锁并竖直，然后重新开始。")]) }
    static var setupTimeout: Self { Self(code: 64, title: L.t("Setup took too long", "设置耗时太久"),
        message: L.t("SkyDive stopped so the local VPN wouldn’t stay on.", "SkyDive 已停止，以免本地 VPN 一直开着。"),
        steps: [L.t("Tap Try again.", "点按重试。"), L.t("If it repeats, restart your iPhone.", "如果反复出现，请重启 iPhone。")]) }

    static var restoreCellular: Self { Self(code: 65, title: L.t("Turn cellular back on", "重新打开蜂窝网络"),
        message: L.t("SkyDive stopped while this iPhone was offline.", "SkyDive 停止时这台 iPhone 处于离线状态。"),
        steps: [restoreStep], fix: .retry) }
    static var restoreStep: String { L.t("Turn off Airplane Mode, or turn Cellular Data back on in Control Center.", "关闭飞行模式，或在控制中心重新打开蜂窝数据。") }

    // MARK: 70–79 Session
    static func session(_ message: String) -> Self {
        Self(code: 70, title: L.t("Session ended", "会话已结束"), message: message)
    }
    static var microphone: Self { Self(code: 71, title: L.t("Microphone is off", "麦克风未开启"),
        message: L.t("Skydive can’t hear you without the microphone.", "没有麦克风，Skydive 听不到你说话。"),
        steps: [L.t("Tap Open Settings and turn on Microphone.", "点按打开设置，开启麦克风。")], fix: .appSettings) }
    static var noMedia: Self { Self(code: 72, title: L.t("Skydive isn’t getting your screen", "Skydive 没有收到你的屏幕"),
        message: L.t("The screen or microphone stopped reaching OpenAI.", "屏幕或麦克风不再传到 OpenAI。"),
        steps: [L.t("Start again, turn on Microphone and choose Share Entire Screen.", "重新开始，打开麦克风并选择共享整个屏幕。"),
                L.t("Check your internet connection. If you normally use a VPN, open the guide from Details to keep it connected.", "检查网络连接。如果你平时使用 VPN，从详情打开指南，了解如何保持它连接。")]) }
    static func service(_ message: String, by name: String = "Skydive") -> Self {
        Self(code: 73, title: L.t("Couldn’t reach \(name)", "无法连接 \(name)"), message: message,
             steps: [L.t("Check your internet connection and try again.", "检查网络连接后重试。"),
                     L.t("If you normally use a VPN, SkyDive Local replaced it for this call. Open the guide from Details to share one VPN instead.", "如果你平时使用 VPN，本次通话中 SkyDive Local 替代了它。从详情打开指南，了解如何改为共享同一个 VPN。")])
    }
    static func account(_ message: String, at name: String = "ChatGPT") -> Self {
        Self(code: 74, title: L.t("\(name) needs attention", "\(name) 需要处理"), message: message, fix: .signIn)
    }
    static func refused(_ trouble: ServiceTrouble) -> Self {
        let message: String, steps: [String]
        switch trouble.kind {
        case .usage:
            message = L.t("Your account has reached its Skydive limit.", "你的账号已达到 Skydive 用量上限。")
            steps = [L.t("Check your Skydive usage in ChatGPT.", "在 ChatGPT 中查看你的 Skydive 用量。"), L.t("Start again after it resets.", "等它重置后再重新开始。")]
        case .access:
            return Self(code: 76, title: L.t("This account can’t use Skydive", "此账号无法使用 Skydive"),
                message: L.t("OpenAI turned down this ChatGPT account. SkyDive is free and has no plan of its own.", "OpenAI 拒绝了这个 ChatGPT 账号。SkyDive 是免费的，没有自己的套餐。"),
                steps: [L.t("Check your ChatGPT plan. Pro and Business Premium include Skydive. Plus only has a limited trial.", "查看你的 ChatGPT 套餐。Pro 和 Business Premium 包含 Skydive，Plus 只有有限试用。"),
                        L.t("In the EEA, the UK and Switzerland, only Business Premium includes it.", "在欧洲经济区、英国和瑞士，只有 Business Premium 包含它。"),
                        L.t("To use another account, sign out in SkyDive and connect ChatGPT again.", "要使用其他账号，在 SkyDive 中退出登录，再重新连接 ChatGPT。")]).traced(trouble.note)
        case .setup:
            message = L.t("Skydive didn’t accept how SkyDive started the call.", "Skydive 不接受 SkyDive 启动通话的方式。")
            steps = [L.t("Update SkyDive in TestFlight, then try again.", "在 TestFlight 中更新 SkyDive，再重试。"),
                     L.t("If it’s up to date, tap Details and send the report.", "如果已是最新版，点按详情并发送报告。")]
        case .expired:
            message = L.t("The call reached the longest time Skydive allows.", "通话达到了 Skydive 允许的最长时长。")
            steps = [L.t("Tap Try again to start a new one.", "点按重试，开始新的通话。")]
        case .backlog, .unacknowledged, .rejected, .other:
            message = L.t("Skydive reported a problem and couldn’t continue. Your setup is fine.", "Skydive 报告了一个问题，无法继续。你的设置没有问题。")
            steps = [L.t("Tap Try again.", "点按重试。"), L.t("If it keeps happening, tap Details and send the report.", "如果反复出现，点按详情并发送报告。")]
        }
        return Self(code: 75, title: L.t("Skydive stopped the call", "Skydive 结束了通话"), message: message, steps: steps).traced(trouble.note)
    }

    /// OpenAI answered the request to start a call with something else.
    static func declined(_ status: Int, _ reply: Data) -> Self {
        let event = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any] ?? [:]
        guard !(500...599).contains(status) else {
            return Self.service(L.t("Skydive isn’t available right now. OpenAI had a problem starting the call.", "Skydive 目前不可用。OpenAI 启动通话时出了问题。")).traced("HTTP \(status)")
        }
        let trouble = ServiceTrouble(event, status: status)
        return Self.refused(trouble).traced("HTTP \(status) \(trouble.note)")
    }

    static let guide = URL(string: "https://github.com/MasLCH957/SkyDive-iOS/blob/main/Docs/Troubleshooting.md")!
    var link: URL { URL(string: Self.guide.absoluteString + "#" + label.lowercased()) ?? Self.guide }

    /// Every fixed entry, for tests and for checking the guide.
    static var all: [Self] { [.localNetwork, .pairWiFi, .pairTimeout, .pairDeclined, .pairLocked, .pairSaved, .pairSetup,
        .vpnPermission, .vpnStart, .vpnLost, .vpnStop,
        .cellular, .notFound, .occupied, .pairingRejected, .identity, .verification, .tunnel, .services, .locked, .internalProblem,
        .developerMode, .supportWiFi, .download, .storage, .integrity, .request, .apple, .denied, .install, .settling, .existing, .inventory, .paused,
        .foreground, .panelOpen, .networkChange, .home, .setupTimeout, .restoreCellular,
        .session("Ended."), .microphone, .noMedia, .service("Unavailable."), .account("Expired."),
        .refused(ServiceTrouble([:])), .refused(ServiceTrouble([:], status: 403))] }
}

/// An error from Skydive, reduced to fixed words. Its own text can quote what
/// was typed or shown, so that text is never kept, displayed or reported.
struct ServiceTrouble: Equatable, Sendable {
    enum Kind: String, Sendable {
        case backlog, unacknowledged, rejected, usage, access, expired, setup, other
    }
    let kind: Kind
    /// Skydive's short name for the error, only if it looks like a name.
    let code: String

    /// `status` is the answer to starting a call. It says more than the text.
    init(_ event: [String: Any], status: Int? = nil) {
        let body = event["error"] as? [String: Any]
        func field(_ name: String) -> String { body?[name] as? String ?? event[name] as? String ?? "" }
        let named = [field("code"), body?["type"] as? String ?? ""].first { !$0.isEmpty } ?? ""
        let plain = !named.isEmpty && named.utf8.count <= 40 &&
            named.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
        code = plain ? named : "unnamed"
        let text = (event["error"] as? String ?? field("message")).lowercased()
        func says(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        if let status {
            kind = [401, 403].contains(status) ? .access : status == 429 ? .usage : .setup
            return
        }
        switch code {
        case "usage_limit_reached", "insufficient_quota": kind = .usage
        case "session_expired": kind = .expired
        case "invalid_session": kind = .setup
        case "forbidden", "unauthorized", "access_denied", "permission_denied", "not_entitled": kind = .access
        default:
            if says("awaiting results") { kind = .backlog }
            else if says("outstanding input") { kind = .unacknowledged }
            else if says("computer-profile event") { kind = .rejected }
            else if says("not entitled", "access denied", "permission denied", "not have access") { kind = .access }
            else { kind = .other }
        }
    }
    var note: String { "\(code) \(kind.rawValue)" }
    /// During a call an error turns down one message or drops what was planned,
    /// and Skydive looks again. It closes the call itself when it is over.
    /// Only these can't get better by carrying on.
    var ends: Bool { kind == .usage || kind == .expired }
}

/// What the search for the pairing service established, apart from any one try.
struct FlightFinding: Equatable, Sendable {
    var last = FlightAttempt.at(.dial, .timeout)
    var cellularOnly = false
    var searched = false
    var answeredForAll = false
    var localNetworkDenied = false
    var developerMode: Bool? = nil
    var withoutWiFi = false
    var throughVPN = false
    var restarted = false
}

extension FlightFault {
    /// Name the most useful cause. Developer Mode comes first because every
    /// later symptom can follow from it.
    static func opening(_ finding: FlightFinding) -> Self {
        let opening = finding.last.opening
        if finding.developerMode == false || opening == .developerMode { return .developerMode }
        switch opening {
        case .pairing: return .pairingRejected
        case .identity: return .identity
        case .locked: return .locked
        case .verification: return .verification
        case .listener, .transport: return .tunnel
        case .discovery: return .services
        case .refused, .unreachable, .timeout, .silent:
            if finding.cellularOnly { return .cellular }
            if finding.answeredForAll { return .occupied }
            if finding.localNetworkDenied && !finding.searched { return .localNetwork }
            return missing(finding)
        case .developerMode: return .developerMode
        case .ready, .local, .stopped: return .internalProblem
        }
    }
    private static func missing(_ finding: FlightFinding) -> Self {
        if finding.withoutWiFi { return .notFoundOffline }
        if finding.throughVPN { return .notFoundThroughVPN }
        if finding.restarted { return .notFoundAfterRestart }
        var fault = Self.notFound
        if finding.developerMode == nil { fault.steps.insert(L.t("Check that Developer Mode is on in Settings → Privacy & Security.", "检查设置 → 隐私与安全性中开发者模式是否已开启。"), at: 0) }
        else if !finding.searched { fault.steps.insert(L.t("Tap Try again once more first.", "先点按重试一次。"), at: 0) }
        return fault
    }
}
