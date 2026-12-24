# MiniSkydive iOS 版设计文档（第一阶段）

日期：2026-12-23。目标设备：Mas 的 iPhone 17 Pro（iOS 27.2.1），免费 Apple ID 侧载 + LocalDevVPN。
蓝本：MiG-NJU/MiniSkydive（Apache-2.0，南京大学）。身体：PallavAg/mobile-dive fork（MasLCH957/mobile-dive，free-sideload 分支）。
新工作分支：本地 `miniskydive`（从 free-sideload 工作区切出，未推送）。

## 1. 为什么是"嫁接"而不是"移植"

| 部件 | MiniSkydive 原实现 | iOS 可行性 | 本方案 |
|---|---|---|---|
| 桌面核心 | Python（src/skydive_agent，runtime.py 1867 行） | iOS 无 Python 运行时可合理嵌入 | 不搬，只借设计 |
| 安卓大脑 | Kotlin（brain/ 约 1680 行） | 语言不通，但逻辑可移植 | 移植逻辑到 Swift |
| 截图+手势 | 安卓无障碍服务 takeScreenshot/dispatchGesture | iOS 无等价能力 | 用 Mobile Dive：开发者配对 + LocalDevVPN 回环 10.7.0.1 + 屏幕共享（iOS 27） |
| 悬浮标注 ink | 安卓悬浮窗 / 桌面 Metal overlay | iOS 普通 App 不能跨 App 悬浮绘制 | 阶段 3 再议（见 §5），第一阶段不做 |
| 离线 ASR | SenseVoice-Small int8 + Silero VAD（sherpa-onnx） | sherpa-onnx 有 iOS 构建，未验证 | 阶段 2 候选；第一阶段用现有 iOS SFSpeechRecognizer（zh-CN） |
| 模型 | 任意 OpenAI 兼容 VLM / OpenAI Realtime / Gemini Live | DeepSeek 直连已通 | 第一阶段 DeepSeek `deepseek-flash`；Gemini Live 阶段 4 候选 |
| 动作协议 | 纯文本 DSL 一行一命令（click X Y / say "..." / done） | 可行，但现有 fork 已是 DeepSeek function calling 且执行器完备 | 保留 tool-call 协议，只移植语义规则（见 §3 取舍） |

## 2. MiniSkydive 可移植设计提炼

通读文件：`agent/prompts.py`（167 行）、`agent/reflector.py`（296 行）、`agent/runtime.py`（关键函数）、
安卓 `SkydiveMobileBrain.kt`（520 行）、`ActionParser.kt`、`OpenAICompatibleClient.kt`、`ConversationMemory.kt`、`LocalSpeechEngine.kt`。

1. **双模式共用一份系统提示词**：`[MODE: FAST_ACTION]` 快执行（无思考、只出命令）与
   `[MODE: LOW_THINK_REFLECT]` 慢反思（只出 JSON 校验），同一 system prompt 保前缀缓存。
   安卓版对应 `[MODE: FAST_ACTION]` / `[MODE: SLOW_REFLECT]`（ConversationMemory.kt 的 MobilePrompts）。
2. **动作协议**：一行一命令 DSL。动词：click/double_click/right_click(长按)/drag/scroll/type/press/
   open_app/open_url/wait/say/noop/done/escalate + 标注 pen/marker/circle/ellipse/label/caption/clear。
   坐标为截图**像素坐标**；执行后下一张截图带**红色十字准星**标记上次落点，供模型自校准。
3. **快循环纪律**：陌生界面一次只发一个改变 UI 的手势，看新截图再决定；click 后可同回合跟 type
   （聚焦-输入），type 后可跟 press enter；纯问答只 say 不点击；优先 open_app 而非翻主屏找图标；
   目标已在屏幕上就直接操作，不重新导航；破坏性动作（付款/删除/发送）须确认。
4. **反思校验**：快循环 burst 达 6 步、模型 escalate、或模型宣称 done 时触发慢反思：
   拿最新截图问模型，严格 JSON `{"task_completed":bool,"should_continue":bool,"next_action_plan":str}`。
   完成→收尾播报；继续→把 next_action_plan 作为 hint 注入快循环；阻塞→播报原因停下。
   解析容错：去 markdown 围栏、正则抠 JSON、别名字段 need_continue/next_step（reflector.py）。
5. **防打转**：同一位置重复点击（容差 24px）或同一命令重复 ≥2 次、重复 open_app 同一应用，
   判定卡住→强制反思换策略（SkydiveMobileBrain.duplicateActionStreak）。
6. **打断（barge-in）**：用户一开口/说"停"立即取消在途 HTTP 与循环（<5ms 目标），
   并往记忆里写一条取消护栏（recordUserCancellation），旧任务永不自动恢复。
   本地零模型即时词：退出/停止/清除标注，partial 阶段就生效。
7. **提前启动（partial launch）**：partial 转写以"打开/启动/返回/往下滑…"开头且够长时，
   话没说完就先启动任务；final 与 partial 意图相同（容忍"吧/啊"等尾词）则让已启动的任务继续，
   不重启。不可逆动作不在 partial 阶段执行。
8. **记忆**：时间戳回合 + 截图；超 28 回合把旧回合压成一行摘要存档；只给最近 6 张截图发原图，
   更早的只留文字占位。桌面版另有 history.txt/frames 归档与 recall_history、run_bash 工具（iOS 不适用）。
9. **主动触发**（桌面版）：屏幕变化 proactive_screen_change 可触发 say/动作，监控类请求确认后
   不轮询 wait，靠流式触发。iOS 屏幕共享帧可做类似事，属后期阶段。
10. **流式执行**：模型输出边流边解析（LineActionParser），say 与标注命令一到就播/画，
    不等整段生成完。现有 fork 的 tool-call 流式 act() 已等价实现。

## 3. 现有 fork 接口（RouterCall / RouterSetup / PhoneMove）

- 语音进：`RouterEars`（SFSpeechRecognizer zh-CN，0.9s 无新词判 final，partial finished=0.6）
  → `RouterCall.listen`：回声过滤、eager 提前思考（Gate 拦住未说完的动作）、
  `PhoneMove.opening` 提前开 App、`PhoneMove.instant` 零模型即时指令（目前仅英文）。
- 循环：`serve(words, gate)` 最多 50 turn；每 turn 截最新帧 `picture()`（JPEG，长边 1024，
  只发最新一张）→ `ask()` 流式 POST `https://api.deepseek.com/chat/completions`
  （setup.body 组装：system=PhoneMove.manual + tools=PhoneMove.tools，thinking 关闭，
  max_tokens 2048，6s 对冲重复请求）→ tool_calls 边到边 `carryOut` → `deliver([Gesture])`
  → perform 回调（FlightLive 经配对通道注入触摸）。屏幕在思考期间变化→Moved 重启本 turn。
  tap 前有 outdated() 局部变化检测防点错。
- 动作集（tool 名）：tap（含 then 连点）/scroll/type_text/open_app/press(home/back/search/
  app_switcher/return/delete)/drag/wait/reply/confirm/hang_up/ignore。坐标千分比（DeepSeek
  pixels=false）。中文输入靠点键盘（TypingLayout），非 ASCII 直输。
- 语音出：reply 工具 → tell() → onAnswer（TTS 在 FlightLive 侧）+ 回声抑制记录。
- 记忆：history 只存文字与 tool 结果，不存图；超 160 条 trim 到最近 90。
- 安全：confirm 工具（付款/删除/外发前问主人）、hang_up 须引用主人原话、ignore 非对它说的话。

与 MiniSkydive 的差距（第一阶段补的）：无反思校验（模型说 done 就真结束）、无防打转、
系统提示词无中文/问答纪律、即时指令无中文、打断后无取消护栏记录。
已有等价物不重复造：提前启动（eager+Gate+opening）、流式执行、回声过滤、屏幕变化重启。

**协议取舍**：不换成 MiniSkydive 的文本 DSL。理由：现有 tool-call 执行器、流式解析、
outdated 防错、confirm/hang_up 安全门都已围绕 function calling 建好；换 DSL 等于重写执行层，
且 DeepSeek tool calling 已在作者测试中验证（10/14）。移植的是 DSL 背后的语义规则与循环纪律。

## 4. 架构（文字版）

```
麦克风 ─ LiveVoice ─ RouterEars(SFSpeechRecognizer zh-CN) ─ partial/final
                                                              │
                              listen(): 回声过滤 / 中文即时词 / 提前开App / Gate
                                                              │ final
屏幕共享帧 ─ PhoneCapture.latestFrame ─ picture() ─┐          ▼
                                                  ├─ serve() 快循环 (FAST_ACTION 等价)
DeepSeek deepseek-flash ◀─ ask() 流式 tool_calls ─┘   │  carryOut → Gesture → perform(配对通道)
                                                  │  RepeatGuard 防打转 ──卡住/burst≥6/宣称完成──┐
                                                  ▼                                                ▼
                                            reply → TTS 播报              reflect() 慢反思 (SLOW_REFLECT)
                                                                          最新截图 + JSON 校验
                                                                          ├ 完成 → 收尾播报
                                                                          ├ 继续 → plan hint 注入快循环
                                                                          └ 阻塞 → 播报原因停下
```

模块划分：
- `MiniBrain.swift`（新增）：反思提示词与 JSON 解析（移植 reflector.py 容错）、
  RepeatGuard（移植 duplicateActionStreak）、中文即时指令/停止词（移植 matchInstant* 与
  EARLY_ACTION_PREFIXES 的中文部分）。纯逻辑、无副作用，便于离线测。
- `PhoneMove.manual`（改）：系统提示词嫁接 MiniSkydive 纪律（中文回复、问答不点击、
  优先 open_app、一次一手势看图确认、破坏性动作 confirm、不重复已成功步骤、完成前自检）。
- `PhoneMove.instant`（改）：英文即时指令后回落到中文即时指令。
- `RouterCall.serve`（改）：burst 计数、RepeatGuard 接入、反思触发与 plan 注入；
  `begin` 打断时写取消护栏进 history。接口（PhoneCall 回调、Gesture、setup.body）不变。

## 5. 分阶段计划（每阶段可独立编译验证）

- **阶段 1（本次）**：提示词 + 反思校验 + 防打转 + 中文即时指令 + 取消护栏。
  验证：CI 编译 → 侧载 → 中文指令跑多步任务，看反思是否纠偏、"停下/回桌面/打开微信"是否即时。
- **阶段 2**：SenseVoice 离线 ASR（sherpa-onnx iOS）替换/并行 SFSpeechRecognizer；
  红色十字准星标注截图（在 picture() 前用 CoreGraphics 画上次 tap 落点）。
  验证：中文识别率对比、落点校准效果。风险：sherpa-onnx iOS 链接与包体积未验证。
- **阶段 3**：屏幕标注 ink 的 iOS 替代——App 内 Live Activity / 画中画小窗显示标注图，
  或仅在截图上画给模型看（模型侧 ink）。跨 App 悬浮绘制在 iOS 不可行，明确放弃原形态。
- **阶段 4**：Gemini Live 全双工通道（Mas 有免费 Key；参考 MiniSkydive realtime_bridge.py
  与 atlas-ios），与 DeepSeek 逐步模式并存可切换。验证：边说边聊延迟、免费额度。
- **阶段 5**：主动触发（屏幕变化 watch）、跨会话记忆摘要持久化（ConversationMemory 式压缩）。

## 6. 风险与未验证项

- 未验证：本机无 Swift 编译器，第一阶段代码只做静态检查（括号平衡、符号引用核对），
  需 CI（xcode-27 runner）编译确认；free-sideload 的 CI 还在抢 runner，未跑通前不叠加推送。
- 未验证：反思调用的额外延迟与费用（每次反思多一张截图+一次请求；上限 3 次/请求封顶）。
  DeepSeek 对无 tools 请求返回纯 JSON 的服从度未测，解析已做容错，失败时按"继续原计划"降级。
- 未验证：中文即时指令与 SFSpeechRecognizer partial 的匹配（同音字、尾词）；即时指令只认
  整句，避免误触发，宁可漏不可错。
- 风险：反思可能误判未完成导致多做步骤——用上限 3 次 + plan 注入而非强制动作来兜底。
- 风险：免费签名 7 天过期、LocalDevVPN 顶掉 Quantumult X/LeafShare——既有约束，不变。
- 许可：MiniSkydive 为 Apache-2.0，移植代码在文件头注明出处；mobile-dive 上游许可见其仓库。
