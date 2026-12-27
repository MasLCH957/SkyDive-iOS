# Credits

SkyDive is maintained by **Mas (MasLCH957)** and builds on these open-source projects:

| Project | Author | What SkyDive took from it | License |
| --- | --- | --- | --- |
| [mobile-dive](https://github.com/PallavAg/mobile-dive) | PallavAg | The base app: on-device pairing, screen sharing, touch control, voice call shell | Apache-2.0 |
| [skydive-ios](https://github.com/JuanQuenga/skydive-ios) | JuanQuenga / Raynan Wuyep and cell-use contributors | The minimal home/settings interface (layout, palette, gradient capsule) and brand artwork | Apache-2.0 |
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | k2-fsa (next-gen Kaldi) | Optional offline speech recognition runtime (SenseVoice ears), pinned 2.0.4 via SwiftPM | Apache-2.0 |
| [SenseVoice](https://github.com/FunAudioLLM/SenseVoice) | FunAudioLLM (Alibaba DAMO) | SenseVoice-Small model, int8 ONNX export by csukuangfj for sherpa-onnx; downloaded in-app, not bundled | Apache-2.0 |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) | Microsoft | Inference runtime under sherpa-onnx (via csukuangfj/onnxruntime-libs 1.32.0) | MIT |
| [MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) | MiG-NJU (Nanjing University) | Agent discipline: reflection check, anti-loop guard, Chinese stop/instant commands | Apache-2.0 |
| [Freefall](https://github.com/walidboulanouar/freefall) | Walid Boulanouar | The macOS command vocabulary used by the ChatGPT / OpenAI Skydive realtime protocol (mouse motion mapped to touch coordinates, `command_extensions`, `drawing`, `previews`, `client_action_freshness`; see `iOS/App/GlideAccount.swift`) | MIT |
| [Hermes-agent](https://github.com/NousResearch/Hermes-agent) | Nous Research | Model-output guards: reply repetition cutoff, empty-response retry, and Markdown cleanup before text-to-speech (iOS/App/ModelGuards.swift) | MIT |
| [harness2](https://github.com/google-research/harness2) | Google Research | Experience-memory shape (cue, lesson, evidence) and success/miss feedback for learned notes (iOS/App/ExperienceStore.swift) | Apache-2.0 |

Third-party components (WebRTC, VoiceGlowKit, RoamRun, iphone-control, idevice,
Instrument Sans, and others) keep their own licenses; see `NOTICE`,
`iOS/App/Apache-2.0.txt`, `Docs/Licenses`, and the notices bundled with each part.

SkyDive is an independent project, unaffiliated with Apple, OpenAI, or the
authors above.
