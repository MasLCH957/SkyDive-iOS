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
  (`ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` only; actool
  generates `CFBundleIcons` with keys `AppIconWave` /
  `AppIconIridescent` / `AppIconSky`).
- Switching uses `UIApplication.setAlternateIconName` with those
  appiconset names; iOS shows its own confirmation alert. Current
  selection reads `alternateIconName` (legacy short aliases from
  pre-2026-12-24 builds are normalized for the checkmark);
  failures surface an alert. Previews use ordinary
  `IconPreviewSky/Wave/Iridescent` imagesets, because appiconsets
  compile into Assets.car and `UIImage(named:)` cannot load them.
- Device check 2026-12-24 found the original hand-written
  `CFBundleIcons` (keys Wave/Iridescent/Sky pointing at loose PNGs
  actool never emits) made the Home Screen show the placeholder
  grid and previews show blue placeholders; fixed as above,
  awaiting device re-verification.

## 2026-12-24 本地化补全 / SenseVoice 优化 / 上游移植 / 竞品优化

### 已实现
- 本地化补全：Help、Your AI/Provider/Router/Advanced、故障目录 177 条、设置长文案、FlightLive/Model 状态、错误、VoiceEngine、About、ActionButton、SenseVoice/Gemini 动态提示全部双语。未译：StartAction Siri 短语（需 .strings）、模型面向文本、诊断报告固定词、DEBUG 页、品牌名。
- SenseVoice：能量 VAD 优化（自适应噪声底分位数+EMA、双阈值迟滞、60ms 开段确认、300ms 预缓冲、750ms hangover、最小段长）；下载 Range 断点续传（暂停保留、失败续传、校验不变，设置页暂停/继续/删除）。
- 上游 PallavAg/mobile-dive 761c0b7（build31）移植第一批：press_and_hold 长按、滚动 stroke/staying/全屏翻页、stay-in-app 文案层、即时口令守卫。JuanQuenga 无更新；MiniSkydive 本地落后于 08f0667（浅克隆未更新）。
- 竞品优化已实现：Gemini Live 上下文压缩+会话恢复+goAway 重连+setup 队列；Barge-in 软暂停（Router+Gemini）；反思调用瘦身（flight.reflectSlim 默认开）。
- 启动图 LaunchMark 换 Sky 天空渐变图标（固定，不随 alternate icon 切换），LaunchInk 背景协调。

### 待做清单（竞品/上游，含理由）
- 上游第二批：回前台 App（Names.rs flight_bring_back + goBack 按 pid）、RecoveryTunnel 事件就绪。需重编 Rust+真机验证。
- 上游第三批：控制中心按钮+Live Activity+后台启动。先验证免费侧载下扩展/Keychain 组签名可行性，再立项；ControlVPN 默认应关（LocalDevVPN/LeafShare 共存）。
- 安全：敏感 App 代码闸门（默认关、名单可编辑）+ takeover 人工接管工具（AutoGLM/Operator 做法）。
- 可靠性：zoom 二次看图工具、本地 OCR 文本锚点（Vision，零费用）、A-B-A-B 循环检测、动作前后状态差异喂模型、中文 App 别名表、固定任务回归集+本地延迟/成功率遥测。
- 成本：历史滞回压缩（KV-cache 友好）、用量账本/预算上限、快慢模型分工（默认关）。明确不做小模型预路由（Atlas 实测更慢更贵）。
- 交互：回复历史、录制保留策略、供应商隐私标注、计划预览（默认关）。

## 2026-12-24 SenseVoice 下载修复 + 清单收尾
- 下载卡 0%：HF URL/Range 实测正常（302→CDN、206、Accept-Ranges）；原实现无数据时静默停在 0%。现加连接状态/已下 MB/速度、25s 无数据看门狗、先自动试 hf-mirror、再明确报错（含 LocalDevVPN 顶掉代理提示），保留续传与 SHA256。
- 已接线：敏感 App 闸门（默认关）+takeover 冻手势、zoom 工具（Router 每请求≤3、Gemini 实时图）、本地 OCR 锚点（默认开可关）、A-B-A-B 循环、历史滞回压缩、用量账本+本月展示+预算开关（默认关）、回复历史、本地遥测+回归集、Siri 短语 AppShortcuts.strings 中英。
- 上游第二批：Names.rs flight_bring_back 已移植、Context.h 声明、flight.bringBack 默认关；Swift 调用点（FlightDriver/FlightLive outside pid）未接，未验证，open_app 路径需真机回归。
- 上游第三批：控制中心/Live Activity 只放源码（iOS/Controls/，含 README 启用步骤），不入 project.yml——免费重签下 Keychain group/AppIdentifierPrefix 对不上且后台启动路径未通，强行嵌入会断现有免费构建。CallControl.swift 在主 App 内为 no-op 降级。

## 2026-12-24 上游第二批回前台 App 接线
- FlightDriver.bringBack(_:)（labels 队列调 flight_bring_back）、FlightLive outside pid 追踪（activate/adopt，stuck 时不更新，与上游一致）、goBack() 在 lastApp 为 nil 时按 pid 回前台，门控 BringBack（flight.bringBack，默认关，设置→助手可开，双语）。
- 同步 iOS/App/Context.h 与 Native/Context.h（prepare.sh 构建时亦覆盖）。
- 未验证：真机回前台效果、Names.rs Path 属性对 open_app 的影响，需 Mas 晚上调试。
