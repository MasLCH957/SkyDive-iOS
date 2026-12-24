# Project state / 项目状态

Last updated: 2026-12-24 (Asia/Shanghai)

Read this file before changing build, signing, pairing, or agent behavior. It records what has actually been verified, what is in progress, and what still needs confirmation. Anything not recorded here is not claimed.

修改构建、签名、配对或 agent 行为之前先读本文件。它记录实际已验证的内容、进行中的事项和仍需确认的事项。没记录在这里的，一律不宣称。

## Repository and branches

- Repository: `MasLCH957/mobile-dive`, fork of [PallavAg/mobile-dive](https://github.com/PallavAg/mobile-dive) (Apache 2.0).
- `free-sideload` — main branch. DeepSeek direct + iOS native speech recognition + unsigned IPA + LocalDevVPN. Preview releases are cut from here.
- `miniskydive` — MiniSkydive agent-brain port (see below). Status kept separate; do not document its behavior as available in `free-sideload`.
- Upstream README instructions for ChatGPT / OpenRouter / TestFlight describe the upstream project, not this fork.

## Verified 已验证

- **Voice screen control works on a real device** (confirmed 2026-12-24): both keyboard text and spoken Chinese commands drive the phone.
- Codemagic free-tier build 2 on `free-sideload` succeeded 2026-12-24 ~00:10 (Asia/Shanghai), commit `4c9b59c`, no paid plan or card. Artifact `mobile-dive-unsigned.ipa`: 13,493,207 bytes, SHA256 `f3389acc25c7e24c9c8389ebdd92a8ec24e11ac155cfb9f7b6aec97bfcdef02d`, Bundle ID `io.github.pallavag.skydive.live`, version 1.0 (27), MinimumOSVersion 27.0, no PlugIns / tunnel extension, speech-recognition usage description present.
- Codemagic build 5 on `free-sideload` (through commit `c9b1d79`, orb-wave fix) succeeded and its IPA was downloaded 2026-12-24 09:19 (Asia/Shanghai): 13,495,918 bytes, SHA256 `04c7ad7e3524fab4a9bd55c25d42576a96582061e3487c5e824dbef4ee2a0ff7`, same Bundle ID / version 1.0 (27) / iOS 27.0 / no PlugIns. This is the preview-release IPA.
- Fixes landed 2026-12-24 and included in build 5:
  - Speech recognition: server fallback when on-device fails, generation guard against restart races, mic gain ×4, errors surfaced (`0d90110`).
  - Pace slider: preset stored separately, really changes screenshot size 768/1024/1280; Chinese pinyin typing guidance (`1e1aaf0`).
  - Orb wave: dB-normalized mic level with slower decay (`c9b1d79`).
- WSL cannot compile this iOS project; Xcode requires macOS.

## In progress 进行中

- `miniskydive` branch: MiniSkydive agent brain stage 1 (reflection / verification verdict, anti-loop repeat guard, immediate Chinese instructions, prompt discipline) is implemented on top of the same fixes. Its Codemagic build 6 was compiling on the morning of 2026-12-24; **result and on-device test not yet recorded** — do not describe `miniskydive` behavior as verified until recorded here.

## Build attempts and constraints 构建约束

- GitHub Actions `xcode-27` never allocated a runner for this fork in the recorded attempts, and scheduled workflows do not fire in the fork. Do not claim a GitHub Actions build path works until a successful run is recorded here.
- Codemagic free tier (250 minutes/month at the time of writing, no card) was sufficient for the recorded builds. Free-tier minutes and runner availability can change; record build number and date for future claims.
- Free Apple ID sideload signing lasts 7 days. Re-signing / reinstalling is expected maintenance, not a regression.
- Sideloading replaces the TestFlight build with the same Bundle ID and requires pairing again.
- Never commit a DeepSeek API key or paste it into issues, logs, or documentation.

## Next steps 下一步

1. Record the `miniskydive` build 6 result here when known; if it succeeds, record its on-device test (install method, pairing, LocalDevVPN, Pair / Check, permissions, exact Chinese voice tasks tested, including failures).
2. Update README status only when the verified / in-progress boundary changes.
3. After installing any new build, record: build number, install method, pairing result, LocalDevVPN connection, Pair / Check result, permissions granted, exact voice task tested. Do not generalize one build's test to later builds.
