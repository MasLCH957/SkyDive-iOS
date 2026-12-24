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

## Not done: SenseVoice offline ASR

MiniSkydive bundles SenseVoice-Small (int8) via sherpa-onnx. Porting needs
the sherpa-onnx iOS static libraries (or building them), the model files
(tens of MB in the IPA), a VAD, and CI changes to fetch and link them.
None of that is in the current Codemagic/GitHub build, and it could not be
verified end-to-end here, so no half-finished engine is shipped. Current
speech recognition is iOS `SFSpeechRecognizer` (zh-CN, on-device first).
Next step when wanted: vendor sherpa-onnx iOS xcframework + SenseVoice
model, add a speech-engine picker, compare Chinese accuracy on device.

## Not done: Gemini Live full-duplex

Gemini Live needs a WebSocket realtime session (audio in/out, screen frames
as video, tool calls over the same socket), a Gemini API key setting, and
its own echo/barge-in handling — a second call engine beside RouterCall,
not a tweak. Shipping an unverified half of it would break the working
voice path, so it is left out. Next step when wanted: add a Gemini Live
engine behind a Settings picker (iOS recognition + model steps vs Gemini
Live), reusing the existing Gesture/perform channel for tool calls.
