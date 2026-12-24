<p align="center"><img src="Website/public/dive.png" alt="" width="86"></p>
<h1 align="center">SkyDive</h1>
<p align="center"><strong>用中文跟 iPhone 说话，看它替你点、划、打字。</strong></p>
<p align="center">任意 OpenAI 兼容接口。不用付费开发者账号。免费侧载。</p>

<p align="center">
  <a href="#快速开始"><img src="https://img.shields.io/badge/iOS-27%2B-334155?style=flat-square&logo=apple&logoColor=white" alt="iOS 27+" /></a>
  <a href="#功能"><img src="https://img.shields.io/badge/AI-任意%20OpenAI%20兼容接口-4d6bfe?style=flat-square" alt="任意 OpenAI 兼容接口" /></a>
  <a href="Docs/Development.md"><img src="https://img.shields.io/badge/构建-Codemagic%20免费版-f59e0b?style=flat-square" alt="Codemagic 免费版构建" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/许可证-Apache%202.0-475569?style=flat-square" alt="Apache-2.0 许可证" /></a>
</p>

<p align="center">
  <a href="README.md">English</a> &nbsp;|&nbsp; <strong>简体中文</strong>
</p>

<p align="center">
  <img width="28%" src="Website/public/ready.webp" alt="准备开始">
  <img width="28%" src="Website/public/listening.webp" alt="会话中聆听">
  <img width="28%" src="Website/public/reply.webp" alt="回答 83 乘 17">
</p>

SkyDive 由 **Mas (MasLCH957)** 维护，把三个开源项目合并成一个 App（`main` 分支，见 [CREDITS.md](CREDITS.md)）：[PallavAg/mobile-dive](https://github.com/PallavAg/mobile-dive) 的本体（本机配对、屏幕共享、触控）、[JuanQuenga/skydive-ios](https://github.com/JuanQuenga/skydive-ios) 的极简 legacy 界面、[MiG-NJU/MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) 的 agent 纪律。上游 Mobile Dive 连 ChatGPT（Skydive）或 OpenRouter、走 TestFlight、自带隧道扩展；SkyDive 走另一条路，为免费 Apple ID 和中文用户而做：

| | 上游 Mobile Dive | SkyDive（`main`） |
|---|---|---|
| 大脑 | ChatGPT / Skydive，或 OpenRouter 模型 | **任意 OpenAI 兼容接口**——DeepSeek / OpenAI / OpenRouter 预设或自定义 Base URL + Key + 模型名，多配置切换 |
| 耳朵 | OpenAI realtime / ElevenLabs | **iOS 原生语音识别**（zh-CN，端侧优先，失败切服务器） |
| Agent | — | MiniSkydive 纪律：反思校验、防打转、中文即时/停止指令、截图标注、跨会话记忆 |
| 分发 | TestFlight，带签名 | **未签名 IPA，免费侧载**（免费 Apple ID 7 天签名） |
| 本地通道 | 内嵌隧道扩展 | **LocalDevVPN**，IPA 内无隧道扩展 |
| 费用 | ChatGPT 套餐或 OpenRouter 用量 | 只付你自己的 API 用量 |

> **状态（2026-12-24）：语音控屏已在真机实测可用**（iPhone 17 Pro，iOS 27.3.1 确认正常）。键盘打字和中文语音指令都能控屏。带日期的已验证 / 进行中 / 未做明细见 [STATE.md](STATE.md)；没记录在那里的，一律不宣称。

## 快速开始

需要：**iOS 27+** 且能开开发者模式的 iPhone、**免费 Apple ID**、装好 [LocalDevVPN](https://apps.apple.com/app/localdevvpn/id6755608044)、一个 OpenAI 兼容接口的 API Key（DeepSeek 就很好）。

1. **侧载 IPA。** 用你常用的侧载工具，以免费 Apple ID 给未签名 IPA 签名安装。签名 **7 天**过期，到期重新签。侧载会覆盖 TestFlight 版（同 Bundle ID），需要重新配对。
2. **信任证书。** 设置 → 通用 → VPN 与设备管理 → 信任你的开发者证书；再到设置 → 隐私与安全性 → **开发者模式**批准 SkyDive，提示重启就重启。
3. **连 LocalDevVPN。** 打开 LocalDevVPN 点 **Connect**，用 SkyDive 期间保持连接——它是 App 访问手机自身开发者服务的本地通道。
4. **配对与检查。** 点 **Pair this iPhone**，允许本地网络，再 **Check connection** 和 **Test one tap**。有红的先修好；每个失败都带代码（如 **MD-31**）和编号步骤，见[故障排查](Docs/Troubleshooting.md)。
5. **填 API 配置。** 设置里选预设（DeepSeek / OpenAI / OpenRouter）或自定义，填 Base URL、API Key、模型名；可存多套配置切换。Key 只存在手机上——不要提交到仓库，不要粘贴到 issue。（旧的 DeepSeek 单 Key 会自动迁移。）
6. **开始说话。** 允许麦克风和语音识别，选**共享整个屏幕**，回到主屏幕说：

   > “打开计算器，算 47 乘 29”
   >
   > “Now add ten.”——中英混说都可以。

   从共享指示器停止，或回到 SkyDive 点 **Stop**。

## 功能

- **Legacy 极简界面**——干净主界面、随音量波动的玻璃球（说话时 Siri 式扩张收缩）、Form 化设置与引导、触感反馈。
- **任意 OpenAI 兼容接口**——预设 + 自定义 Base URL / Key / 模型名，多配置随时切换。
- **MiniSkydive agent 纪律**——慢反思校验、防重复动作、中文即时与停止指令。见 [Docs/MiniSkydive-stages.md](Docs/MiniSkydive-stages.md)。
- **截图标注**——坐标网格 + 上次点击的红色十字，只画在发给模型的图上（设置 → Assistant，默认开）。
- **跨会话记忆**——简短任务摘要（最新 20 条）存在手机上并注入提示词；不存截图、Key 或验证码。设置里可查看/清除。
- **主动提醒**（默认关）——空闲时屏幕大变化触发一次模型判断要不要开口。每次检查都是付费请求，所以默认关。
- **共享时录制**（默认关）——会话期间录画面+语音存相册；主界面也有录制按钮。
- **中文输入**——简体中文（拼音）键盘；`type_text` 打拼音点候选词。

## 已修复问题

2026-12-24 在真机上发现并修复的真实问题——这就是「能编译」和「能用」的区别：

- **语音识别没反应。** 强制端侧识别静默失败、重启竞态、麦克风音量弱。修复：失败切苹果服务器识别、代次保护、麦克风增益 ×4、错误显示出来。（`0d90110`）
- **Fastest 滑杆拖不动。** 三档对应不同模型被判定回 Fastest。修复：档位单独存储并真实影响截图尺寸 768 / 1024 / 1280。（`1e1aaf0`）
- **中文输入一直点预输入栏。** 修复：打拼音点候选词，禁止反复点预输入。（`1e1aaf0`）
- **说话时光球不波动。** 修复：分贝归一化 + 衰减放慢。（`c9b1d79`）
- **Check 误报 VPN off。** 合并及后续修复。（`fbb2491`、`097057f`）
- **没有简体中文键盘。** 已加拼音键盘。（`fbb2491`）
- **玻璃球构建在 Swift 类型检查超时**（build15/16）。拆分表达式、标注类型修复（`95f7586`、`5384e93`）；最新构建结果知道后记录在 [STATE.md](STATE.md)。

## 工作原理

ScreenCaptureKit 捕获屏幕，iOS 语音识别在手机上把语音转文字。截图和转写**直连你配置的 API 接口**（用你的 Key），模型返回工具调用（点、划、打字、打开 App…），App 通过 LocalDevVPN 访问手机自身的配对开发者服务执行。没有桌面中继、没有中间商、IPA 内没有隧道扩展。

**隐私明说：** 会话期间，你的屏幕（包括通知）和语音指令会发送给你选的模型服务商。请在场监督，打开敏感内容前先停止。API Key 只离开手机去向该服务商鉴权。

## 自己构建

不用 Mac。SkyDive 在 Codemagic 免费版构建未签名 IPA（撰写时每月 250 分钟，未绑卡）。GitHub Actions 先试过，但 `xcode-27` runner 池一直分配不到机器、定时 workflow 也不触发——不要依赖它。WSL 不能编译 iOS，Xcode 只有 macOS 版。

细节：[Docs/Development.md](Docs/Development.md#free-sideload-build-path)。

## 已知限制

- **7 天签名。** 免费 Apple ID 侧载每周过期，重新签名是日常维护，不是 bug。
- **需要 iOS 27+ 和开发者模式。** 从未配对过的手机首次使用未经验证。
- **侧载覆盖 TestFlight**（同 Bundle ID），需要重新配对。
- **同时只能一个 VPN。** 连接期间 LocalDevVPN 占 VPN 槽位。
- **竖屏解锁。** 控制在解锁竖屏下工作。
- **真 Pause 未做。** SenseVoice 离线识别、Gemini Live 全双工也未做——原因和下一步见 [Docs/MiniSkydive-stages.md](Docs/MiniSkydive-stages.md)。
- **实验性质。** 个人项目，公开学习中。[STATE.md](STATE.md) 记录实际已验证的内容。

## 出处与许可证

SkyDive 由 Mas 维护，基于 [PallavAg/mobile-dive](https://github.com/PallavAg/mobile-dive)、[JuanQuenga/skydive-ios](https://github.com/JuanQuenga/skydive-ios)、[MiG-NJU/MiniSkydive](https://github.com/MiG-NJU/MiniSkydive)——完整致谢见 [CREDITS.md](CREDITS.md)。独立项目，与 Apple、OpenAI、DeepSeek 及上述作者无关。

[Apache 2.0](LICENSE) · [许可证与致谢](NOTICE) · [架构与真机测试](Docs/Architecture.md) · [参与贡献](CONTRIBUTING.md)
