<p align="center"><img src="Website/public/dive.png" alt="" width="86"></p>
<h1 align="center">Mobile Dive — DeepSeek 直连，免费侧载</h1>
<p align="center"><strong>用中文对 iPhone 说话，看它自己点按、滑动、打字。</strong></p>
<p align="center">不需要 ChatGPT 订阅。不需要 OpenRouter。不需要付费 Apple 开发者账号。</p>

<p align="center">
  <a href="https://github.com/MasLCH957/mobile-dive/releases"><img src="https://img.shields.io/badge/%E9%A2%84%E8%A7%88%E7%89%88-%E6%9C%AA%E7%AD%BE%E5%90%8D%20IPA-0ea5e9?style=flat-square&logo=apple&logoColor=white" alt="预览版未签名 IPA" /></a>
  <a href="#快速开始"><img src="https://img.shields.io/badge/iOS-27%2B-334155?style=flat-square&logo=apple&logoColor=white" alt="iOS 27+" /></a>
  <a href="#工作原理"><img src="https://img.shields.io/badge/AI-DeepSeek%20%E7%9B%B4%E8%BF%9E-4d6bfe?style=flat-square" alt="DeepSeek 直连" /></a>
  <a href="Docs/Development.md"><img src="https://img.shields.io/badge/%E6%9E%84%E5%BB%BA-Codemagic%20%E5%85%8D%E8%B4%B9%E7%89%88-f59e0b?style=flat-square" alt="Codemagic 免费版构建" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Apache%202.0-475569?style=flat-square" alt="Apache-2.0 许可证" /></a>
</p>

<p align="center">
  <a href="README.md">English</a> &nbsp;|&nbsp; <strong>简体中文</strong>
</p>

<p align="center">
  <img width="28%" src="Website/public/ready.webp" alt="Mobile Dive 就绪">
  <img width="28%" src="Website/public/listening.webp" alt="会话中聆听">
  <img width="28%" src="Website/public/reply.webp" alt="回答 83 乘 17">
</p>

这是 [PallavAg/mobile-dive](https://github.com/PallavAg/mobile-dive) 的实验性 fork。上游连接 ChatGPT（Skydive）或 OpenRouter，通过 TestFlight 分发，带隧道扩展。这个 fork 走另一条路，为免费 Apple ID 和中文用户而改：

| | 上游 | 本 fork（`free-sideload`） |
|---|---|---|
| 大脑 | ChatGPT / Skydive，或 OpenRouter 模型 | **DeepSeek API 直连**——用你自己的 Key，无中转 |
| 耳朵 | OpenAI 实时语音 / ElevenLabs | **iOS 原生语音识别**，支持中文 |
| 分发 | TestFlight，已签名 | **未签名 IPA，免费侧载**（免费 Apple ID 7 天签名） |
| 本地通道 | 内置隧道扩展 | **LocalDevVPN**，IPA 内无隧道扩展 |
| 费用 | ChatGPT 订阅或 OpenRouter 用量 | 仅 DeepSeek API 用量 |

> **当前状态（2026-12-24）：语音控屏已在真机实测可用。**键盘打字和中文语音指令都能控屏。当前预览版 IPA 在 [Releases](https://github.com/MasLCH957/mobile-dive/releases) 页——未签名，需自行侧载。带日期的已验证 / 进行中明细见 [STATE.md](STATE.md)。

## 快速开始

你需要：一台 **iOS 27+**、可开启开发者模式的 iPhone，一个**免费 Apple ID**，装好 [LocalDevVPN](https://apps.apple.com/app/localdevvpn/id6755608044)，以及一个在 [platform.deepseek.com](https://platform.deepseek.com) 申请的 **DeepSeek API Key**。

1. **侧载 IPA。**从 [Releases](https://github.com/MasLCH957/mobile-dive/releases) 下载 `mobile-dive-unsigned.ipa`，用你常用的侧载工具以免费 Apple ID 签名安装。签名有效期 **7 天**，到期重新签名。侧载会覆盖 TestFlight 版（同一 Bundle ID），需要重新配对。
2. **信任证书。**设置 → 通用 → VPN 与设备管理 → 信任你的开发者证书。再到设置 → 隐私与安全性 → **开发者模式** 中批准 Mobile Dive；提示重启就重启。
3. **连接 LocalDevVPN。**打开 LocalDevVPN 点 **Connect**。使用 Mobile Dive 期间保持连接——它是 App 访问手机自身开发者服务的本地通道。
4. **配对与检查。**在 Mobile Dive 里点 **Pair this iPhone**，允许本地网络，再点 **Check connection** 和 **Test one tap**。有红色报错先修好再往下走；每个失败都有错误码（如 **MD-31**）和分步修复说明，见[排障指南](Docs/Troubleshooting.md)。
5. **粘贴 DeepSeek Key。**在设置里粘贴你的 DeepSeek API Key。它只存在手机上——切勿提交到仓库，也不要贴到 issue 里。
6. **开始说话。**点 **Start talking**，允许麦克风和语音识别，选择**共享整个屏幕**，然后回到主屏幕说：

   > “打开计算器，算 47 乘 29”
   >
   > “再加十。”——中文英文混说都可以。

   停止：点共享指示器，或回到 Mobile Dive 点 **Stop**。

## 已修复问题

2026-12-24 在真机上发现并修复的真实问题——这正是“能编译”和“真能用”之间的差距：

- **语音识别没反应。**强制端侧识别失败被吞掉、重启互相竞态、麦克风音量太弱。现在：端侧失败自动切苹果服务器识别，代次保护消除重启竞态，麦克风增益 ×4，错误直接显示出来不再吞掉。(`0d90110`)
- **Fastest 档位滑杆拖不动。**三档对应不同模型，界面被判定回 Fastest。现在档位单独存储，并真实影响发给模型的截图尺寸：768 / 1024 / 1280。(`1e1aaf0`)
- **中文输入一直点预输入栏。**虚拟硬件键盘打不出汉字。现在 `type_text` 打拼音后点候选词，并被明确禁止反复点预输入区。(`1e1aaf0`)
- **说话时光球不波动。**线性峰值平方后归零。现在麦克风电平做分贝归一化并放慢衰减，光球会随你的声音起伏。(`c9b1d79`)

## 分支说明

- **`free-sideload`**——你要用的分支。DeepSeek 直连 + iOS 原生语音 + 未签名 IPA。语音控屏已真机验证；预览版 Release 从这里切。
- **`miniskydive`**——进行中。把 [MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) 的 agent 大脑（反思 / 校验判定、防打转重复守卫、中文即时指令、提示词纪律）移植到这条控制通道上。第一阶段已完成；其构建与真机实测**尚未记录为已验证**——相信它的任何说法之前先看 [STATE.md](STATE.md)。

两个分支的状态分开看。一个分支合入的修复，不代表另一个分支也有。

## 工作原理

ScreenCaptureKit 捕获屏幕。iOS 语音识别在手机上把你的声音转成文字。截图和转写文本用你的 Key **直连 DeepSeek API**；DeepSeek 返回工具调用（点按、滑动、打字、打开 App……），App 通过 LocalDevVPN 到达手机自身的配对开发者服务来执行。没有桌面中继，没有 OpenRouter 中间商，IPA 里也没有隧道扩展。

**隐私，说清楚：**会话运行期间，你的屏幕——包括通知——和你的语音指令会发送给 DeepSeek。请在场监督，打开敏感内容前先停止。你的 API Key 除向 DeepSeek 鉴权外不离开手机。

## 自己构建

不需要 Mac。本 fork 在 Codemagic 免费版上构建未签名 IPA（撰写时每月 250 分钟，未绑卡）。先试过 GitHub Actions，但 `xcode-27` runner 池从未给这个 fork 分配到机器，定时 workflow 在这里也不触发——不要依赖它。WSL 无法构建 iOS App；Xcode 仅支持 macOS。

细节，包括已验证的构建记录和安装新 build 后要记录什么：[Docs/Development.md](Docs/Development.md#free-sideload-build-path-fork)。

## 已知限制

- **7 天签名。**免费 Apple ID 侧载每周过期。重新签名是日常维护，不是 bug。
- **需要 iOS 27+ 和开发者模式。**从未配对过的手机首次使用未经验证。
- **侧载覆盖 TestFlight**（同一 Bundle ID），并强制重新配对。
- **VPN 一次只能开一个。**连接期间 LocalDevVPN 占用 VPN 位置。
- **竖屏、解锁状态。**控制在解锁竖屏下工作。
- **实验性质。**这是个人 fork，边学边做。会有粗糙之处；[STATE.md](STATE.md) 记录实际验证过的内容，没记录在那里的，一律不宣称。

## 出处与许可证

上游 Mobile Dive 作者为 [PallavAg](https://github.com/PallavAg)——App 本体、配对流程、上面的截图和大部分代码都是他的。`miniskydive` 分支的 agent 纪律借鉴自 MiG-NJU 的 [MiniSkydive](https://github.com/MiG-NJU/MiniSkydive)。本 fork 独立，与 Apple、OpenAI、DeepSeek 无关。

[Apache 2.0](LICENSE) · [许可证与致谢](NOTICE) · [架构与真机测试](Docs/Architecture.md) · [参与贡献](CONTRIBUTING.md)
