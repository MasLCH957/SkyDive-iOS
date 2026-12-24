# MiniSkydive stages in SkyDive

SkyDive grafts design pieces from MiG-NJU/MiniSkydive (Apache-2.0) onto the
Mobile Dive body. Done so far:

- Stage 1: slow-reflection verification, duplicate-action guard, Chinese
  instant commands and stop phrases, cancellation guardrail.
- Screenshot marks: faint coordinate grid (every 100 of 0–1000, labelled)
  plus a red crosshair on the last tap, drawn only on the picture sent to
  the model. Settings → Assistant → Mark screenshots (on by default).
- Cross-session memory: short task summaries (task + outcome, newest 20)
  stored on the phone and injected into the system prompt. No screenshots,
  keys, passwords or codes are stored. Settings → Assistant → Remember
  sessions, with view/clear.
- Proactive watching: while idle, a big screen change triggers one model
  judgement on whether to speak up (incoming call, alert, finished timer).
  Five-minute cooldown, at most six checks an hour, off by default because
  each check is a paid request. Settings → Assistant → Proactive watching.

## Done (unverified on device): SenseVoice offline ASR

Optional third voice engine (Settings -> Voice, off by default):
sherpa-onnx 2.0.4 pinned via SwiftPM in `iOS/project.yml` (its manifest
checksums the iOS static xcframework; onnxruntime-libs 1.32.0). The
SenseVoice-Small int8 model (239,233,841-byte `model.int8.onnx` +
315,894-byte `tokens.txt`, pinned Hugging Face revision of
csukuangfj's sherpa-onnx export) is not bundled: the owner downloads it
in Settings (about 240 MB, Wi-Fi recommended), SHA-256 verified, stored
in Application Support, deletable there. Energy VAD segments the mic,
the segment is re-decoded about once a second for partials and once at
sentence end; `<|...|>` tags are stripped. Missing/corrupt model fails
with a message and the owner can switch back to iOS speech. Not yet
device-verified: download, recognition quality/latency, memory.

## Not done: Gemini Live full-duplex

Gemini Live needs a WebSocket realtime session (audio in/out, screen frames
as video, tool calls over the same socket), a Gemini API key setting, and
its own echo/barge-in handling — a second call engine beside RouterCall,
not a tweak. Shipping an unverified half of it would break the working
voice path, so it is left out. Next step when wanted: add a Gemini Live
engine behind a Settings picker (iOS recognition + model steps vs Gemini
Live), reusing the existing Gesture/perform channel for tool calls.


## Language selection

- Settings → Language: interface language (Follow system / 简体中文 / English,
  default follow system, applies immediately via `L.t` in `Language.swift`)
  and speech language (中文（普通话）default / English / 粤语 / 日本語 /
  한국어), independent and persisted.
- Speech language drives the iOS recognizer locale (zh-CN/en-US/zh-HK/
  ja-JP/ko-KR), the SenseVoice `language` parameter (zh/en/yue/ja/ko),
  the Gemini Live and router model instructions, and spoken-reply voice.
- Localized: main screen, settings (including Voice/Recording/Assistant/
  Privacy/About titles and rows), setup guide titles/subtitles/buttons,
  page Done button.
- Not yet localized (stay English): Help page body, Your AI / provider /
  router / advanced pages, fault catalogue messages, setup-details long
  copy, guide footnotes, status strings produced inside FlightLive/
  FlightModel, error messages, voice-engine names/notes, About footer.

## App icon switching

- Settings → App Icon: three-way picker over artwork derived from the
  SkyDive original (JuanQuenga/skydive-ios) — Sky sky-gradient
  (primary `AppIcon`, default), Wave sound-wave rings
  (`AppIconWave`), Iridescent sheen with sparkle
  (`AppIconIridescent`). `AppIconSky` (same Sky artwork) is also
  registered as an alternate in `iOS/project.yml`
  (`ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` +
  `CFBundleIcons/CFBundleAlternateIcons`: Wave/Iridescent/Sky).
- Switching uses `UIApplication.setAlternateIconName`; iOS shows its
  own confirmation alert. Current selection reads
  `alternateIconName`; failures surface an alert. Previews load the
  compiled icon files from the bundle when present, SF Symbol
  otherwise. Not yet device-verified.
