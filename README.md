<p align="center"><img src="Website/public/dive.png" alt="" width="86"></p>
<h1 align="center">SkyDive</h1>
<p align="center"><strong>Talk to your iPhone in Chinese, watch it tap, swipe and type for you.</strong></p>
<p align="center">Any OpenAI-compatible API. No paid Apple Developer account. Free sideload.</p>

<p align="center">
  <a href="#quick-start"><img src="https://img.shields.io/badge/iOS-27%2B-334155?style=flat-square&logo=apple&logoColor=white" alt="iOS 27+" /></a>
  <a href="#features"><img src="https://img.shields.io/badge/AI-any%20OpenAI--compatible%20API-4d6bfe?style=flat-square" alt="Any OpenAI-compatible API" /></a>
  <a href="Docs/Development.md"><img src="https://img.shields.io/badge/Build-Codemagic%20free%20tier-f59e0b?style=flat-square" alt="Codemagic free tier build" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Apache%202.0-475569?style=flat-square" alt="Apache-2.0 License" /></a>
</p>

<p align="center">
  <strong>English</strong> &nbsp;|&nbsp; <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img width="28%" src="Website/public/ready.webp" alt="Ready to start">
  <img width="28%" src="Website/public/listening.webp" alt="Listening during a session">
  <img width="28%" src="Website/public/reply.webp" alt="Answer to 83 times 17">
</p>

SkyDive is maintained by **Mas (MasLCH957)**. It merges three open-source projects into one app on `main` (see [CREDITS.md](CREDITS.md)): the [PallavAg/mobile-dive](https://github.com/PallavAg/mobile-dive) body (on-device pairing, screen sharing, touch control), the minimal legacy interface from [JuanQuenga/skydive-ios](https://github.com/JuanQuenga/skydive-ios), and the agent discipline of [MiG-NJU/MiniSkydive](https://github.com/MiG-NJU/MiniSkydive). Upstream Mobile Dive connects to ChatGPT (Skydive) or OpenRouter and ships through TestFlight with a tunnel extension. SkyDive takes a different path, built for a free Apple ID and a Chinese-speaking user:

| | Upstream Mobile Dive | SkyDive (`main`) |
|---|---|---|
| Brain | ChatGPT / Skydive, or OpenRouter models | **Any OpenAI-compatible API** — DeepSeek / OpenAI / OpenRouter presets or custom Base URL + key + model, multiple saved profiles |
| Ears | OpenAI realtime / ElevenLabs | **iOS native speech recognition** (zh-CN, on-device first, server fallback) |
| Agent | — | MiniSkydive discipline: reflection check, anti-loop guard, Chinese instant/stop commands, screenshot marks, cross-session memory |
| Distribution | TestFlight, signed | **Unsigned IPA, free sideload** (7-day free Apple ID signature) |
| Local channel | Embedded tunnel extension | **LocalDevVPN**, no tunnel extension in the IPA |
| Cost | ChatGPT plan or OpenRouter usage | Your own API usage only |

> **Status (2026-12-25): build 36 is out** — unsigned IPA in [Releases](https://github.com/MasLCH957/SkyDive-iOS/releases). Voice screen control and typed tasks both work on a real device (iPhone 17 Pro Max, iOS 27.3.1): e.g. “打开微信，下滑找到文件传输助手，发送这里是skydive” runs end to end. Dated verified / in-progress / not-done details live in [STATE.md](STATE.md); anything not recorded there is not claimed.

## Quick start

You need: an iPhone on **iOS 27+** with Developer Mode available, a **free Apple ID**, [LocalDevVPN](https://apps.apple.com/app/localdevvpn/id6755608044) installed, and an API key for an OpenAI-compatible provider (DeepSeek works well).

1. **Sideload the IPA.** Sign the unsigned IPA with your free Apple ID using your usual sideload tool. The signature lasts **7 days**, then re-sign. Sideloading replaces the TestFlight build (same Bundle ID), so you will pair again.
2. **Trust the certificate.** Settings → General → VPN & Device Management → trust your developer certificate. Also approve SkyDive in Settings → Privacy & Security → **Developer Mode**; restart if prompted.
3. **Connect LocalDevVPN.** Open LocalDevVPN and tap **Connect**. Keep it connected while you use SkyDive — it is the local channel the app uses to reach the phone's own developer services.
4. **Pair and check.** Tap **Pair this iPhone**, allow Local Network, then **Check connection** and **Test one tap**. Fix anything red first; every failure shows a code (such as **MD-31**) with numbered steps, see the [troubleshooting guide](Docs/Troubleshooting.md).
5. **Add your API profile.** In Settings, pick a preset (DeepSeek / OpenAI / OpenRouter) or Custom, fill in Base URL, API key and model name. You can save several profiles and switch. The key stays on the phone — never commit it, never paste it into an issue. (An old DeepSeek-only key migrates automatically.)
6. **Start talking.** Allow the microphone and speech recognition, choose **Share Entire Screen**, then go Home and say:

   > “打开计算器，算 47 乘 29”
   >
   > “Now add ten.” — mixed Chinese and English both work.

   Stop from the sharing indicator, or return to SkyDive and tap **Stop**.

## Features

- **Legacy minimal UI** — clean home screen with a volume-reactive glass orb (Siri-style expansion while you speak), Form-style settings and onboarding, haptic feedback.
- **Any OpenAI-compatible API** — presets plus custom Base URL / key / model, multiple profiles, switch anytime.
- **MiniSkydive agent discipline** — slow-reflection verification, duplicate-action guard, Chinese instant and stop commands. See [Docs/MiniSkydive-stages.md](Docs/MiniSkydive-stages.md).
- **Screenshot marks** — coordinate grid + red crosshair on the last tap, drawn only on the picture sent to the model (Settings → Assistant, on by default).
- **Cross-session memory** — short task summaries (newest 20) stored on the phone and injected into the prompt; no screenshots, keys or codes stored. View/clear in Settings.
- **Proactive watching** (off by default) — while idle, a big screen change triggers one model judgement on whether to speak up. Each check is a paid request, hence off by default.
- **Record while sharing** (off by default) — record screen + voice during a session and save to Photos; also a record button on the home screen.
- **Chinese typing** — Simplified Chinese (pinyin) keyboard support; `type_text` types pinyin, then taps only the candidate with the exact characters (homophones are rejected; swipe the row or retype if the characters are missing).
- **Developer console** — tap the version line in Settings 5×: millisecond task log (`ask turn=…`, `step …`, deliver receipts), screen-share lifecycle, the last flight report (`Shared picture … tracks`), a filter field and Copy all. Logs mask API keys and typed text.
- **Voice stop / pause** — say 停 / 暂停 (or tap Pause) to stop the current task while sharing stays on; say 继续, tap Resume, or type a new task to go on.
- **Typed tasks** — type an instruction instead of speaking; the same tools run, with a sticky guard so microphone noise cannot freeze them.
- **Name guard** (build 36) — when a tap in a messaging task lands on a name that sounds like the requested one but is written with other characters (宏 vs 鸿), the tap is held and you are asked out loud with word hints (鸿雁的鸿 / 宏伟的宏). Answer 是 / 不是 by voice or on the Allow card. Speech-recognizer alternatives (n-best) raise the same question when the name was mis-heard.

## What's fixed

Real bugs found on device and fixed on 2026-12-24 / 12-25 — the difference between “compiles” and “actually usable”:

- **Voice stop blocked the next typed task, and the stop confirmation was silent.** Voice stop set the call paused, so `reply`/`speak` refused both the typed task and the spoken confirmation. A voice stop is now lifted by typing, by Resume, or by saying 继续. (build 32)
- **Saying 停 / 取消 with nothing running paused the call.** Stop phrases now act only on running work. (build 32)
- **Short commands were swallowed as echo.** The 50 % overlap filter treated “打开设置” as echo of “已打开计算器”; echo now needs the whole phrase contained (75 % only for 6+ tokens), TTL capped at 10 s. (build 32)
- **An uncertain gesture was retried.** The driver now returns sent / notSent / uncertain; uncertain receipts are never re-sent, only navigation gestures known not to have been sent are retried once. (build 32)
- **Screen sharing killed itself when the system picker was slow.** The 6 s “no microphone audio” timer ran before `startCapture()` returned; it now starts after, the start bound is 20 s, and reports end with `tracks frame=… audio=…`. (build 32 / 34)
- **`Shared picture` was missing from reports** (shared size only set for folds / landscape, track snapshot taken after teardown) and **task counting lost `tasks` / `first` when the first model turn was retried** — both fixed. (build 34)
- **Typed text leaked into the developer log.** `deliver text("zhelishi")` was plain text; now `text("***")`. (build 33)
- **Wrong homophone contact in WeChat (黄志宏 typed or searched as 黄志鸿).** The prompt reads the chat list first, then Contacts, never global search / search history / homophones, and checks the chat header (build 35); build 36 adds the code-level name guard with spoken confirmation and speech n-best alternatives.
- **Release version could not be told apart.** `CURRENT_PROJECT_VERSION` stayed 27 for builds 27–31; it is now bumped every build. (build 32+)
- **Speech recognition did nothing.** Forced on-device recognition failed silently, restarts raced, mic level too weak. Now: server fallback, generation guard, mic gain ×4, errors surfaced. (`0d90110`)
- **The Fastest pace slider wouldn't move.** Paces mapped to different models and the UI snapped back. Pace is stored separately and really changes screenshot size: 768 / 1024 / 1280. (`1e1aaf0`)
- **Chinese typing tapped the pre-input bar forever.** Now types pinyin, taps the candidate, never keeps tapping pre-input. (`1e1aaf0`)
- **The orb didn't move while speaking.** dB-normalized mic level with slower decay. (`c9b1d79`)
- **Check falsely reported “VPN off”.** Fixed in the merge and follow-up (`fbb2491`, `097057f`).
- **No Simplified Chinese keyboard.** Pinyin keyboard added (`fbb2491`).
- **Glass orb builds timed out in the Swift type checker** (builds 15/16). Expressions broken up and types annotated (`95f7586`, `5384e93`); latest build result is recorded in [STATE.md](STATE.md) when known.

## How it works

ScreenCaptureKit captures the screen. iOS speech recognition turns your voice into text on the phone. Screenshots and the transcript go **directly to the API endpoint you configured** with your key; the model replies with tool calls (tap, swipe, type, open app…), and the app executes them through the phone's paired developer services, reached over LocalDevVPN. No desktop relay, no middleman, no tunnel extension in the IPA.

**Privacy, plainly:** while a session runs, your screen — including notifications — and your spoken commands are sent to the model provider you chose. Stay present, supervise, and stop before opening anything sensitive. Your API key never leaves the phone except to authenticate to that provider.

## Build it yourself

No Mac needed. The unsigned IPA is built on GitHub Actions (workflow **SkyDive Build**, `workflow_dispatch` or the 20-minute schedule; the `xcode-27` runner works as of 2026-12-25) and on Codemagic's free tier (250 minutes/month at the time of writing, no card attached). The Actions workflow checks out the `free-sideload` branch, which is kept in sync with `main`, and uploads `unsigned-mobile-dive` as an artifact. WSL cannot build iOS apps; Xcode is macOS-only.

Details: [Docs/Development.md](Docs/Development.md#free-sideload-build-path).

## Known limits

- **7-day signature.** Free Apple ID sideloading expires weekly. Re-signing is routine maintenance, not a bug.
- **iOS 27+ and Developer Mode required.** First use on a never-paired phone is unverified.
- **Sideloading replaces TestFlight** (same Bundle ID) and forces re-pairing.
- **One VPN at a time.** LocalDevVPN occupies the VPN slot while connected.
- **Portrait, unlocked.** Controls work in unlocked portrait mode.
- **Pause is not a freeze.** Pause stops listening and taps; the call, screen share and microphone stay on. SenseVoice offline ASR and Gemini Live are selectable in Settings (iOS speech recognition plus your OpenAI-compatible API is the default); details in [Docs/MiniSkydive-stages.md](Docs/MiniSkydive-stages.md).
- **Experimental.** A personal project, learning in public. [STATE.md](STATE.md) records what is actually verified.

## Credits and license

SkyDive is maintained by Mas and builds on [PallavAg/mobile-dive](https://github.com/PallavAg/mobile-dive), [JuanQuenga/skydive-ios](https://github.com/JuanQuenga/skydive-ios) and [MiG-NJU/MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) — full attribution in [CREDITS.md](CREDITS.md). Independent and unaffiliated with Apple, OpenAI, DeepSeek, or the authors above.

[Apache 2.0](LICENSE) · [Licenses and credits](NOTICE) · [Architecture and device tests](Docs/Architecture.md) · [Contributing](CONTRIBUTING.md)
