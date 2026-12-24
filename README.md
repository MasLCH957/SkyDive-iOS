<p align="center"><img src="Website/public/dive.png" alt="" width="86"></p>
<h1 align="center">Mobile Dive — DeepSeek direct, free sideload</h1>
<p align="center"><strong>Talk to your iPhone in Chinese, watch it tap, swipe and type for you.</strong></p>
<p align="center">No ChatGPT plan. No OpenRouter. No paid Apple Developer account.</p>

<p align="center">
  <a href="https://github.com/MasLCH957/mobile-dive/releases"><img src="https://img.shields.io/badge/Preview-unsigned%20IPA-0ea5e9?style=flat-square&logo=apple&logoColor=white" alt="Preview unsigned IPA" /></a>
  <a href="#quick-start"><img src="https://img.shields.io/badge/iOS-27%2B-334155?style=flat-square&logo=apple&logoColor=white" alt="iOS 27+" /></a>
  <a href="#how-it-works"><img src="https://img.shields.io/badge/AI-DeepSeek%20direct-4d6bfe?style=flat-square" alt="DeepSeek direct" /></a>
  <a href="Docs/Development.md"><img src="https://img.shields.io/badge/Build-Codemagic%20free%20tier-f59e0b?style=flat-square" alt="Codemagic free tier build" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Apache%202.0-475569?style=flat-square" alt="Apache-2.0 License" /></a>
</p>

<p align="center">
  <strong>English</strong> &nbsp;|&nbsp; <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img width="28%" src="Website/public/ready.webp" alt="Mobile Dive ready to start">
  <img width="28%" src="Website/public/listening.webp" alt="Listening during a session">
  <img width="28%" src="Website/public/reply.webp" alt="Answer to 83 times 17">
</p>

This is an experimental fork of [PallavAg/mobile-dive](https://github.com/PallavAg/mobile-dive). Upstream connects to ChatGPT (Skydive) or OpenRouter and ships through TestFlight with a tunnel extension. This fork takes a different path, built for a free Apple ID and a Chinese-speaking user:

| | Upstream | This fork (`free-sideload`) |
|---|---|---|
| Brain | ChatGPT / Skydive, or OpenRouter models | **DeepSeek API, direct** — your own key, no relay |
| Ears | OpenAI realtime / ElevenLabs | **iOS native speech recognition**, Chinese included |
| Distribution | TestFlight, signed | **Unsigned IPA, free sideload** (7-day free Apple ID signature) |
| Local channel | Embedded tunnel extension | **LocalDevVPN**, no tunnel extension in the IPA |
| Cost | ChatGPT plan or OpenRouter usage | DeepSeek API usage only |

> **Status (2026-12-24): voice screen control works on a real device.** Keyboard text and spoken Chinese commands both drive the phone. The current preview IPA is on the [Releases](https://github.com/MasLCH957/mobile-dive/releases) page — unsigned, sideload it yourself. Dated verified / in-progress details live in [STATE.md](STATE.md).

## Quick start

You need: an iPhone on **iOS 27+** with Developer Mode available, a **free Apple ID**, [LocalDevVPN](https://apps.apple.com/app/localdevvpn/id6755608044) installed, and a **DeepSeek API key** from [platform.deepseek.com](https://platform.deepseek.com).

1. **Sideload the IPA.** Download `mobile-dive-unsigned.ipa` from [Releases](https://github.com/MasLCH957/mobile-dive/releases) and sign it with your free Apple ID using your usual sideload tool. The signature lasts **7 days**, then re-sign. Sideloading replaces the TestFlight build (same Bundle ID), so you will pair again.
2. **Trust the certificate.** Settings → General → VPN & Device Management → trust your developer certificate. Also approve Mobile Dive in Settings → Privacy & Security → **Developer Mode**; restart if prompted.
3. **Connect LocalDevVPN.** Open LocalDevVPN and tap **Connect**. Keep it connected while you use Mobile Dive — it is the local channel the app uses to reach the phone's own developer services.
4. **Pair and check.** In Mobile Dive, tap **Pair this iPhone**, allow Local Network, then **Check connection** and **Test one tap**. Fix anything red before going further; every failure shows a code (such as **MD-31**) with numbered steps, see the [troubleshooting guide](Docs/Troubleshooting.md).
5. **Paste your DeepSeek key.** In Settings, paste your DeepSeek API key. It stays on the phone — never commit it, never paste it into an issue.
6. **Start talking.** Tap **Start talking**, allow the microphone and speech recognition, choose **Share Entire Screen**, then go Home and say:

   > “打开计算器，算 47 乘 29”
   >
   > “Now add ten.” — mixed Chinese and English both work.

   Stop from the sharing indicator, or return to Mobile Dive and tap **Stop**.

## What's fixed

Real bugs found on device and fixed on 2026-12-24 — this is the difference between “compiles” and “actually usable”:

- **Speech recognition did nothing.** Forced on-device recognition failed silently, restarts raced each other, and the mic level was too weak. Now: on-device failure falls back to Apple's server recognition, a generation guard kills restart races, mic gain is ×4, and errors are shown instead of swallowed. (`0d90110`)
- **The Fastest pace slider wouldn't move.** The three paces mapped to different models and the UI snapped back to Fastest. The pace is now stored separately and really changes the screenshot size sent to the model: 768 / 1024 / 1280. (`1e1aaf0`)
- **Chinese typing tapped the pre-input bar forever.** A virtual hardware keyboard cannot produce Han characters. `type_text` now types pinyin and taps the candidate word, and is told never to keep tapping the pre-input area. (`1e1aaf0`)
- **The orb didn't move while speaking.** Linear peak levels squared themselves to zero. Mic level is now dB-normalized with slower decay, so the orb breathes with your voice. (`c9b1d79`)

## Branches

- **`free-sideload`** — the branch you want. DeepSeek direct + iOS native speech + unsigned IPA. Voice control verified on device; preview releases are cut from here.
- **`miniskydive`** — work in progress. Ports the agent brain of [MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) (reflection / verification verdicts, anti-loop repeat guard, immediate Chinese instructions, prompt discipline) onto this control channel. Stage 1 is in; its build and on-device test are **not yet recorded as verified** — see [STATE.md](STATE.md) before believing anything about it.

Keep the two branches' status separate. A fix landing on one does not mean the other has it.

## How it works

ScreenCaptureKit captures the screen. iOS speech recognition turns your voice into text on the phone. Screenshots and the transcript go **directly to the DeepSeek API** with your key; DeepSeek replies with tool calls (tap, swipe, type, open app…), and the app executes them through the phone's paired developer services, reached over LocalDevVPN. There is no desktop relay, no OpenRouter middleman, and no tunnel extension in the IPA.

**Privacy, plainly:** while a session runs, your screen — including notifications — and your spoken commands are sent to DeepSeek. Stay present, supervise, and stop before opening anything sensitive. Your API key never leaves the phone except to authenticate to DeepSeek.

## Build it yourself

No Mac needed. This fork builds an unsigned IPA on Codemagic's free tier (250 minutes/month at the time of writing, no card attached). GitHub Actions was tried first, but the `xcode-27` runner pool never allocated a machine for this fork, and scheduled workflows don't fire here — don't rely on it. WSL cannot build iOS apps; Xcode is macOS-only.

Details, including the verified build record and what to log after installing a new build: [Docs/Development.md](Docs/Development.md#free-sideload-build-path-fork).

## Known limits

- **7-day signature.** Free Apple ID sideloading expires weekly. Re-signing is routine maintenance, not a bug.
- **iOS 27+ and Developer Mode required.** First use on a never-paired phone is unverified.
- **Sideloading replaces TestFlight** (same Bundle ID) and forces re-pairing.
- **One VPN at a time.** LocalDevVPN occupies the VPN slot while connected.
- **Portrait, unlocked.** Controls work in unlocked portrait mode.
- **Experimental.** This is a personal fork, learning in public. Expect rough edges; [STATE.md](STATE.md) records what is actually verified, and anything not recorded there is not claimed.

## Credits and license

Upstream Mobile Dive is by [PallavAg](https://github.com/PallavAg) — the app, the pairing flow, the screenshots above and most of the code are theirs. The `miniskydive` branch borrows its agent discipline from [MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) by MiG-NJU. This fork is independent and unaffiliated with Apple, OpenAI, or DeepSeek.

[Apache 2.0](LICENSE) · [Licenses and credits](NOTICE) · [Architecture and device tests](Docs/Architecture.md) · [Contributing](CONTRIBUTING.md)
