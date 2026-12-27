# Project state / 项目状态

Last updated: 2026-12-24 (Asia/Shanghai)

Read this file before changing build, signing, pairing, or agent behavior. It records what has actually been verified, what is in progress, and what is not done. Anything not recorded here is not claimed.

修改构建、签名、配对或 agent 行为之前先读本文件。它记录实际已验证的内容、进行中的事项和未做的事项。没记录在这里的，一律不宣称。

## Repository / 仓库

- Repository: `MasLCH957/SkyDive-iOS`, single `main` branch. App name: **SkyDive**, maintained by Mas (About page credits Mas).
- Merged 2026-12-24 (`fbb2491`): free-sideload + MiniSkydive brain + legacy UI into one `main`. The old fork repository was renamed `skydive-ios-legacy`; its `free-sideload` / `miniskydive` branch status is historical and does not describe `main`.
- Built on PallavAg/mobile-dive, JuanQuenga/skydive-ios, MiG-NJU/MiniSkydive, and Freefall (walidboulanouar/freefall, macOS command vocabulary for the Skydive realtime protocol) — see [CREDITS.md](CREDITS.md). Upstream ChatGPT / OpenRouter / TestFlight instructions describe upstream, not SkyDive.

## Verified 已验证

- **Voice screen control works on a real device** (iPhone 17 Pro; confirmed usable on iOS 27.3.1, 2026-12-24): keyboard text and spoken Chinese commands both drive the phone.
- Legacy UI stages implemented: minimal home layout keeping the volume-reactive orb, Form-style settings/onboarding, haptics (`100eb0f`, assets `e4af3f4`/`afde809`); sponsor/follow links removed (`c6437d1`).
- Any OpenAI-compatible API provider (`49cf451`): DeepSeek / OpenAI / OpenRouter presets + custom Base URL / key / model, multiple profiles, old DeepSeek key auto-migrates; invalid Base URL now errors instead of silently failing (`ba1429a`, `25cca3e`).
- Record while sharing toggle, default off (`a3552f7`), plus home-screen record button, screenshot marks, cross-session memory and proactive watching (`6628389`; details in [Docs/MiniSkydive-stages.md](Docs/MiniSkydive-stages.md)).
- Glass orb with Siri-style volume expansion (`0a784e6`). Builds 15/16 failed on Swift type-checker timeouts; fixed by breaking up expressions and annotating types (`95f7586`, `5384e93`). **Latest build result after `5384e93` not yet recorded here.**
- Fixes from the pre-merge free-sideload line, included in `main`: speech-recognition server fallback + generation guard + mic gain ×4 + surfaced errors (`0d90110`); pace slider stored separately, screenshot sizes 768/1024/1280, Chinese pinyin typing (`1e1aaf0`); orb dB-normalized level (`c9b1d79`); VPN-off false report (`fbb2491`, `097057f`); Simplified Chinese pinyin keyboard (`fbb2491`).
- Pre-merge verified IPA record (historical, free-sideload build 5): `mobile-dive-unsigned.ipa`, 13,495,918 bytes, SHA256 `04c7ad7e3524fab4a9bd55c25d42576a96582061e3487c5e824dbef4ee2a0ff7`, Bundle ID `io.github.pallavag.skydive.live`, version 1.0 (27), MinimumOSVersion 27.0, no PlugIns / tunnel extension. This does **not** verify any later `main` build.
- WSL cannot compile this iOS project; Xcode requires macOS.

## In progress 进行中

- Recording the latest `main` build result (after the orb type-checker fixes) and its on-device test here.
- True Pause is not implemented yet.

## Not done 未做

- **SenseVoice offline ASR** and **Gemini Live full-duplex**: reasons and next steps in [Docs/MiniSkydive-stages.md](Docs/MiniSkydive-stages.md). Current speech recognition is iOS `SFSpeechRecognizer` (zh-CN, on-device first).

## Build attempts and constraints 构建约束

- Codemagic free tier (250 minutes/month at the time of writing, no card) is the working build path for unsigned IPAs; see [Docs/Development.md](Docs/Development.md#free-sideload-build-path).
- GitHub Actions `xcode-27` never allocated a runner in the recorded attempts, and scheduled workflows do not fire. Do not claim a GitHub Actions build path works until a successful run is recorded here.
- Free Apple ID sideload signing lasts 7 days. Re-signing is expected maintenance, not a regression. Sideloading replaces the TestFlight build with the same Bundle ID and requires pairing again.
- LocalDevVPN is the local control channel; the IPA contains no tunnel extension.
- Never commit an API key or paste it into issues, logs, or documentation.


## 2026-12-24 evening regression fix / 晚间回归修复

- Device test of build28 (Bundle ID `com.maslch.skydive`): typed "打开微信" failed, voice opened WeChat but did not send a message, calculator opened but did not compute; recording saved flipped. Icon switching, provider model list and language switching verified OK. SenseVoice offline voice opened Calculator from Home; typed input and in-app voice still failed.
- Root cause found by bisect vs the 2026-12-24 ~11:30 build: barge-in soft pause froze deliveries and returned failure, and echo filtering never matched Chinese (no spaces, one token), so TTS/ambient partials froze multi-step tasks after opening an app. Screenshot marks/OCR anchors and slim reflection also defaulted on.
- Fix in this commit (pending device verification): deliver waits out the soft pause instead of failing, navigation gestures are exempt, typed tasks ignore microphone partials, Chinese echo tokens are per-character; marks/OCR/slim-reflection default off (fresh keys so stored values do not keep them on); recorder flip removed; voice stop/resume syncs the in-app Pause/Resume button; developer console added (tap version in Settings five times) with task log, switch states and copy-all, no API keys logged.
- Pending device verification: typed open WeChat, voice send message, calculator 10+10, recording orientation, voice stop then continue (voice and button), SenseVoice in-app, return-to-foreground.
- Build30 dev log (2026-12-24 21:09): typed open WeChat hit `deliver refused: alive=false`, model improvised Home search taps; softPaused still fired on short partials during/around typed tasks; ocr=true and sensitiveGate=true in the log despite default-off; step names doubled in log (open_appopen_app). Voice stop/reply verified OK.
- Follow-up fix (pending device verification): deliver waits up to 8s for a dead channel and retries once, failure reason is told to the model, prompt forbids opening apps via Home search/Spotlight; typed-task guard is sticky against voice/eager begins, barge-in needs >=4 chars and half-overlap echo counts, freeze log states reason; OCR anchors and sensitive gate keys bumped (v3 / v2) so stored true values do not carry over, both default off; streaming tool-name dedupe fixes doubled step names.
- Pending device verification (next build): typed open WeChat first try, no softPaused lines during typed tasks, dev log shows ocr=false sensitiveGate=false, step names single, voice send message, calculator 10+10, recording orientation.

## 2026-12-24 build32 review fixes / 审查后修复

- Mas's screen-sharing failure after build31 was a stale install/container (all builds 27–31 reported `1.0 (27)` because `CURRENT_PROJECT_VERSION` was never bumped); reinstall restored sharing. Version is now 32.
- Capture.swift: the 6 s "no microphone audio" watchdog now counts from `stream.startCapture()` returning, not from before it, because the system share can take ~5 s to start and the old timer killed a freshly started session. The 12 s start timeout gets its own "couldn't start sharing" message and runs from `captureStartedAt` once capture has started. The report's `Shared picture` fact now ends with `tracks frame=0/1 audio=0/1` so a missing microphone can be told apart from a missing picture.
- RouterCall: stop phrases only act on running work (idle "停/取消/算了" no longer pauses the call); voice stop is lifted by typing a task or tapping Resume; stop confirmation avoids resume words so it is not echo-filtered; echo filtering requires whole containment for short phrases (75% only for 6+ tokens); typed-task guard is cleared on stop/pause/instant; deliver waits for the channel before waiting for a clear gate (6 s), retries only navigation gestures that were definitely not sent, never retries an uncertain receipt, and reports the real failure reason.
- DevLog: serialised with a recursive lock, redacts more key prefixes without skipping later keys, masks typed `"text"` tool arguments and logs typed tasks by length only.
- Safety gate: an explicit pre-v2 stored value is migrated once to the v2 key and shown in Settings.
- Pending device verification: typed open WeChat first try, voice stop then typed task, voice stop then "继续", voice send message, calculator 10+10, recording orientation, share start on a freshly selected "Share Entire Screen".

## 2026-12-25 build33 developer log improvements / 开发者日志增强

- DevLog timestamps now include milliseconds; `ask turn=N history=…` marks every model request boundary and `session end model=… tasks=… turns=… steps=… first=… each=… undelivered=… softPaused=…` writes the router tally into the log on close (the `router-tally` pref was stale after the 23:50 task even though the call ended).
- The newest flight report is persisted as `DevLog.lastReport` (so `Shared picture … tracks frame/audio` can be read after leaving the call screen) and shown in the developer console with its own copy button; the console gains a log filter field and line counts.
- Capture logs its lifecycle: present / picker cancelled / picker failed / rejected not-whole-display / rejected microphone-off / filter accepted / stream started / ready / end with reason and frame+audio track flags.
- `deliver` log lines mask typed text (`text("***")`), closing the remaining plain-text leak seen in the 23:50 task log (`deliver text("zhelishi"): ok`); `flight start/end` lines include test flag and shared-picture note.
- Version bumped to 33.

## 2026-12-25 build34 log follow-up / 日志回归修复

- Build33 device log review found: `Shared picture` missing from `flight end` and `lastReport` because `PhoneCapture.note` only had `content` on fold/landscape and `trackNote` only after `terminate()`; `session end tasks=0 first=-` when the first model turn was retried past `turn == 0`; retried `ask` turns had no reason; screen-share start took 9.3–9.5 s against a 12 s bound.
- Fixes: `note` always sets shared size and reports live `tracks frame/audio` before terminate; start timeout raised to 20 s; `serve` counts the task once on the first completed turn (`counted`), so `requests`, `first` and `router-tally` are written again; `ask retry turn=… reason=…` logged for screen-moved and error retries.

## 2026-12-25 build35 contact lookup and Chinese typing prompt / 联系人查找与中文输入提示

- Device feedback: WeChat global search matched a wrong homophone name (黄志鸿 vs 黄志宏), and its saved search-history row compounded the mistake. Prompt now: scroll the chat list for the exact name first; if absent open the Contacts tab (通讯录) and search there; avoid global web search; never tap search history, near-matches or homophones; verify the chat header before sending.
- Chinese typing: instructions and `type_text` description now require reading the candidate row and tapping only the exact characters; swipe candidates or erase/retype when the exact word is missing; never pick a homophone.

## 2026-12-25 build36 name guard and spoken confirmation / 名字守卫与语音确认

- `RouterCall` name guard: before a tap, tasks that look up a person ("给X发…", 联系/发给/发消息/打电话…) OCR the current frame (on-device, 0.6 s cap, `anchors(force: true)`) and find the text under the tap point. If it is a 2-4 character Chinese name that sounds like a name in the instruction but is written with other characters (宏 vs 鸿), the tap is held and the owner is asked out loud through `OwnerAsk` with per-character hints ("鸿雁的鸿 / 宏伟的宏"). Yes -> tap goes ahead and the spelling is confirmed for the rest of the call; No -> the step fails back to the model with the correct spelling to search for. Asked only on taps; search-history rows are not banned when the characters match. `askName` fails open when the question cannot be shown.
- Alternatives from speech recognition: `RouterEars.Words` now carries `alts` (n-best `transcriptions` plus `SFTranscriptionSegment.alternativeSubstrings`), and `nameDoubt` also asks when an alternate transcript spells the name differently, covering mis-heard names as well as mis-tapped ones.
- Spoken answers: while a question is waiting (`asked`), a whole short "是/是的/对/可以…" or "不是/不对/不行…" answers it by voice before echo filtering; other speech is ignored until the answer arrives. `session end` now reports `guard=N`.
- Not changed: build35 prompt rules (now measured, not the source of truth), contextualStrings biasing (no reliable name source without Contacts permission), `taps` batches and `press_and_hold` are not gated.
- Version bumped to 36.

## Next steps 下一步

1. Record the latest `main` build number/result and on-device test (install method, pairing, LocalDevVPN, Pair / Check, permissions, exact Chinese voice tasks tested, including failures).
2. Implement true Pause, then record its device test here.
3. Update README status only when the verified / in-progress boundary changes. Do not generalize one build's test to later builds.
