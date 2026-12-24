import AVFoundation
import Foundation
import Security

/// Which ears a call uses: iOS speech recognition plus the configured
/// OpenAI-compatible model, or Gemini Live full-duplex (one WebSocket:
/// audio and screen frames up, native audio and tool calls down).
/// Gemini Live is opt-in; the iOS path stays the default and untouched.
enum VoiceEngine: String, CaseIterable, Identifiable {
    case ios, sensevoice, gemini
    var id: String { rawValue }
    var name: String {
        switch self {
        case .ios: return L.t("iOS speech + your API", "iOS 语音 + 你的 API")
        case .sensevoice: return L.t("SenseVoice offline + your API", "SenseVoice 离线 + 你的 API")
        case .gemini: return "Gemini Live"
        }
    }
    var note: String {
        switch self {
        case .ios: return L.t("Default, works offline for speech", "默认，语音识别可离线")
        case .sensevoice: return L.t("On-phone Chinese recognition, model download below", "本机中文识别，在下方下载模型")
        case .gemini: return L.t("Full-duplex voice, needs a Gemini key", "全双工语音，需要 Gemini 密钥")
        }
    }
    var icon: String {
        switch self {
        case .ios: return "ear.fill"
        case .sensevoice: return "waveform.badge.mic"
        case .gemini: return "waveform"
        }
    }
}

enum GeminiChoice {
    static let engineKey = "flight.voiceEngine"
    static let modelKey = "flight.geminiModel"
    static var engine: VoiceEngine {
        get { UserDefaults.standard.string(forKey: engineKey).flatMap(VoiceEngine.init) ?? .ios }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: engineKey) }
    }
    static var model: String {
        get {
            let saved = UserDefaults.standard.string(forKey: modelKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return saved.isEmpty ? "gemini-live-1" : saved
        }
        set { UserDefaults.standard.set(newValue, forKey: modelKey) }
    }
}

/// The owner's Gemini key, in its own Keychain slot. It is sent only to
/// Google's Live endpoint and never logged.
enum GeminiVault {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "MobileDive") + ".gemini",
         kSecAttrAccount as String: "live"]
    }
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static var saved: Bool { read() != nil }
    static func write(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count < 1000, !key.contains(where: { $0.isWhitespace }) else {
            throw GlideError.account(L.t("That doesn't look like an API key.", "这看起来不像 API 密钥。"))
        }
        let fields: [String: Any] = [kSecValueData as String: Data(key.utf8),
                                     kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw GlideError.account(L.t("Unlock your phone to save the key.", "解锁手机以保存密钥。")) }
    }
    static func clear() {
        _ = SecItemDelete(query as CFDictionary)
    }
}

/// Gemini Live as a PhoneCall: the same gestures, consent and owner checks
/// as RouterCall, over one BidiGenerateContent WebSocket. Protocol per
/// Google's Live API WebSocket guide (setup first, realtimeInput audio
/// 16 kHz PCM16 / video JPEG, serverContent audio 24 kHz PCM16,
/// toolCall -> toolResponse).
/// Internal signal: the server sent goAway and a resumption handle is
/// held, so redial at once instead of failing the call.
private enum GeminiReconnect: Error { case goAway }

@MainActor final class GeminiLiveCall: PhoneCall {
    private let microphone = LiveVoice(rate: 16_000)
    var voice: any VoiceInput { microphone }
    private(set) var counters = [String: Int]()
    private(set) var errors = 0
    private(set) var mayRejoin = true
    private(set) var busyAt = 0.0

    var valid: (() -> Bool)?
    var clear: (() -> Bool)?
    var perform: ((Gesture) async throws -> GestureReceipt)?
    var onConnected: (() async throws -> Void)?
    var onAnswer: ((String) -> Void)?
    var onAsk: ((OwnerAsk) async -> Bool)?
    var onAsked: ((OwnerAsk) -> Void)?
    var onStep: ((SessionStep) -> Void)?
    var onFrame: (() -> Void)?
    var onError: ((FlightFault?) -> Void)?
    var onHangup: (() -> Void)?
    var onTrouble: ((String) -> Void)?

    private var socket: URLSessionWebSocketTask?
    private var session: URLSession?
    private var capture: PhoneCapture?
    private var active = false
    private var paused = false
    private var greeted = false
    private var frames: Task<Void, Never>?
    private var lastFrameSent = 0.0
    private var lastTap: (x: Double, y: Double)?
    private var asked: (id: UUID, yes: Bool?)?
    private var heard = ""
    // Session resumption, memory only: the latest handle from
    // sessionResumptionUpdate, resent in setup after a drop or goAway.
    private var resumeHandle: String?
    private(set) var tokenTotal = 0
    private var lastUsageTotal = 0
    private var setupDone = false
    private var flushing = false
    private var pending: [[String: Any]] = []
    private var reconnects = 0
    private var closed = false
    // Soft pause: while the owner is speaking (or just barged in), gesture
    // dispatch waits instead of acting on a plan they may be replacing.
    private var freezeUntil = 0.0
    private var actionsFrozen: Bool { now < freezeUntil }
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var alive: Bool { active && valid?() == true }

    // Playback of Gemini's native audio (24 kHz PCM16), with an envelope
    // so the orb swells while it speaks, like SpokenReply.
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private static let sound = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
    private var playUntil = 0.0
    private var envelope: [(start: Double, level: Float)] = []
    var speechLevel: Float {
        guard let slice = envelope.last(where: { $0.start <= now }), now - slice.start < 0.35 else { return 0 }
        return slice.level
    }

    func connect(account: GlideAccount, capture: PhoneCapture, earlier: String?) async throws {
        guard let key = GeminiVault.read() else {
            throw GlideError.account(L.t("Add your Gemini key in Settings first.", "请先在设置中添加 Gemini 密钥。"))
        }
        self.capture = capture
        closed = false
        preparePlayer()
        microphone.send = { [weak self] data in
            Task { @MainActor [weak self] in self?.sendAudio(data) }
        }
        // One call, possibly several sockets: a goAway with a resumption
        // handle redials at once, a drop retries with backoff, and only a
        // failure that outlasts the budget reaches FlightLive.
        while true {
            let usedHandle = resumeHandle != nil
            do {
                try await runSocket(key: key)
                return
            } catch GeminiReconnect.goAway {
                teardownSocket()
                if closed { return }
                reconnects += 1
                guard reconnects <= 5 else {
                    throw FlightFault.service(L.t("Gemini Live is closing this session. Start again.", "Gemini Live 正在关闭此会话，请重新开始。"), by: "Gemini")
                }
            } catch is CancellationError {
                teardownSocket()
                throw CancellationError()
            } catch {
                let wasSetup = setupDone
                teardownSocket()
                if closed { return }
                // A handle the server no longer accepts fails before
                // setupComplete; drop it and fall back to a fresh session.
                let staleHandle = usedHandle && !wasSetup
                if staleHandle { resumeHandle = nil }
                guard greeted || staleHandle else { throw error }
                reconnects += 1
                guard reconnects <= 5 else { throw error }
                onTrouble?("gemini reconnect \(reconnects)")
                try? await Task.sleep(for: .seconds(Self.backoff(reconnects)))
                if closed { return }
            }
        }
    }
    /// 0.5 s doubling to an 8 s cap, for reconnect attempts 1...5.
    private static func backoff(_ attempt: Int) -> Double {
        min(0.5 * pow(2.0, Double(attempt - 1)), 8)
    }
    private func teardownSocket() {
        setupDone = false
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        session?.invalidateAndCancel()
        session = nil
    }
    private func runSocket(key: String) async throws {
        var parts = URLComponents()
        parts.scheme = "wss"
        parts.host = "generativelanguage.googleapis.com"
        parts.path = "/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
        parts.queryItems = [URLQueryItem(name: "key", value: key)]
        guard let url = parts.url else { throw GlideError.account(L.t("That Gemini key can't be used.", "该 Gemini 密钥无法使用。")) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config)
        self.session = session
        let socket = session.webSocketTask(with: url)
        self.socket = socket
        setupDone = false
        socket.resume()
        // Setup goes first and alone; everything else queues until
        // setupComplete (sending earlier closes the socket with 1007).
        try await send(Self.setupMessage(folds: capture?.pose?.folds == true, handle: resumeHandle))
        while true {
            let message = try await socket.receive()
            let data: Data
            switch message {
            case .data(let raw): data = raw
            case .string(let text): data = Data(text.utf8)
            @unknown default: continue
            }
            guard let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            try await handle(body)
            if closed { return }
        }
    }

    private func handle(_ body: [String: Any]) async throws {
        if let update = body["sessionResumptionUpdate"] as? [String: Any] {
            noteResumption(update)
        }
        if let usage = body["usageMetadata"] as? [String: Any] {
            noteUsage(usage)
        }
        if body["setupComplete"] != nil {
            guard !setupDone else { return }
            setupDone = true
            reconnects = 0
            busyAt = now
            startFrames()
            if !greeted {
                greeted = true
                active = true
                try await onConnected?()
            } else {
                // Resumed or fresh after a drop: show the current screen
                // at once, without rerunning FlightLive's opening.
                sendFrame()
            }
            await flushPending()
            // The server closes an idle socket after 120 s; frames and
            // microphone audio keep it fed from here.
            return
        }
        if body["goAway"] != nil {
            guard resumeHandle != nil else {
                onTrouble?("gemini goAway")
                throw FlightFault.service(L.t("Gemini Live is closing this session. Start again.", "Gemini Live 正在关闭此会话，请重新开始。"), by: "Gemini")
            }
            onTrouble?("gemini goAway reconnect")
            throw GeminiReconnect.goAway
        }
        if let call = body["toolCall"] as? [String: Any] {
            await answerTools(call)
        }
        guard let content = body["serverContent"] as? [String: Any] else { return }
        if content["interrupted"] as? Bool == true {
            flushPlayer()
            noteUserVoice()
        }
        if let input = content["inputTranscription"] as? [String: Any],
           let text = input["text"] as? String, !text.isEmpty {
            noteUserVoice()
        }
        if let turn = content["modelTurn"] as? [String: Any],
           let parts = turn["parts"] as? [[String: Any]] {
            for part in parts {
                if let inline = part["inlineData"] as? [String: Any],
                   let encoded = inline["data"] as? String,
                   let raw = Data(base64Encoded: encoded) {
                    play(raw)
                }
                if let text = part["text"] as? String, !text.isEmpty {
                    onAnswer?(String(text.prefix(2048)))
                }
            }
        }
        if let out = content["outputTranscription"] as? [String: Any],
           let text = out["text"] as? String, !text.isEmpty {
            heard += text
            onAnswer?(String(heard.prefix(2048)))
        }
        if content["turnComplete"] as? Bool == true {
            heard = ""
            busyAt = now
            freezeUntil = 0
        }
    }
    private func noteResumption(_ update: [String: Any]) {
        // While the model speaks or runs tools the update says
        // resumable: false with no handle; keep the last good one.
        let resumable = update["resumable"] as? Bool ?? true
        guard resumable, let handle = update["newHandle"] as? String, !handle.isEmpty else { return }
        resumeHandle = handle
    }
    private func noteUsage(_ usage: [String: Any]) {
        let total = (usage["totalTokenCount"] as? NSNumber)?.intValue ?? 0
        guard total > 0 else { return }
        // The server reports a running total; add only the growth so
        // repeated reports don't double-count. A smaller total means a
        // fresh session started counting again.
        let growth = total >= lastUsageTotal ? total - lastUsageTotal : total
        tokenTotal += growth
        lastUsageTotal = total
        _ = UsageLedger.record(model: "gemini-live", promptTokens: 0, completionTokens: 0, totalTokens: growth, costUSD: nil)
    }
    private func noteUserVoice() {
        freezeUntil = max(freezeUntil, now + 1.2)
    }

    // MARK: Sending

    private func send(_ body: [String: Any]) async throws {
        guard let socket, let data = try? JSONSerialization.data(withJSONObject: body),
              let text = String(data: data, encoding: .utf8) else {
            throw FlightFault.service(L.t("Couldn't reach Gemini Live.", "无法连接 Gemini Live。"), by: "Gemini")
        }
        try await socket.send(.string(text))
    }
    private func sendQuietly(_ body: [String: Any]) {
        guard setupDone, !flushing else { queue(body); return }
        Task { [weak self] in try? await self?.send(body) }
    }
    /// Held until setupComplete, then flushed in order. Audio from a
    /// reconnect gap is kept briefly; the oldest audio goes first when
    /// the queue fills, never a tool response or typed words.
    private func queue(_ body: [String: Any]) {
        pending.append(body)
        while pending.count > 240 {
            let stale = pending.firstIndex { ($0["realtimeInput"] as? [String: Any])?["audio"] != nil }
            pending.remove(at: stale ?? 0)
        }
    }
    private func flushPending() async {
        guard !flushing else { return }
        flushing = true
        while setupDone, !pending.isEmpty {
            let body = pending.removeFirst()
            try? await send(body)
        }
        flushing = false
    }
    private func sendAudio(_ data: Data) {
        guard active, !paused else { return }
        // The owner speaking over silence (not echo of Gemini's own
        // voice) freezes gesture dispatch until they finish. This runs
        // off the microphone, so it lands even mid-tool-call.
        if now > playUntil + 0.3, now - microphone.lastLoud < 0.15 {
            noteUserVoice()
        }
        // While Gemini speaks through the speaker and the owner chose not
        // to listen over answers, hold the microphone (echo guard).
        if !SpeechChoice.open, now < playUntil + 0.25 { return }
        let blob: [String: Any] = ["data": data.base64EncodedString(), "mimeType": "audio/pcm;rate=16000"]
        sendQuietly(["realtimeInput": ["audio": blob]])
    }
    private func startFrames() {
        frames?.cancel()
        frames = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.active else { return }
                self.sendFrame()
            }
        }
    }
    /// One JPEG a second at most, marked like RouterCall's pictures.
    private func sendFrame() {
        guard !paused, now - lastFrameSent >= 1.0,
              let image = capture?.latestFrame, ScreenFrame.hasContrast(image) else { return }
        lastFrameSent = now
        let mark = MarkChoice.enabled
        let tap = lastTap
        Task { [weak self] in
            let photo = await Task.detached(priority: .userInitiated) {
                ScreenPatch.photo(image, tall: 768, quality: 0.7, mark: mark, lastTap: tap)
            }.value
            guard let self, let photo, self.active, !self.paused else { return }
            self.onFrame?()
            let blob: [String: Any] = ["data": photo.data.base64EncodedString(), "mimeType": "image/jpeg"]
            self.sendQuietly(["realtimeInput": ["video": blob]])
        }
    }

    // MARK: Tools

    private func answerTools(_ call: [String: Any]) async {
        let calls = call["functionCalls"] as? [[String: Any]] ?? []
        var responses: [[String: Any]] = []
        for entry in calls {
            let name = entry["name"] as? String ?? ""
            let id = entry["id"] as? String ?? ""
            let args = entry["args"] as? [String: Any] ?? [:]
            let argsText = (try? JSONSerialization.data(withJSONObject: args))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            busyAt = now
            let note = await carryOut(name: name, arguments: argsText)
            responses.append(["name": name, "id": id, "response": ["result": note]])
        }
        if !responses.isEmpty {
            sendQuietly(["toolResponse": ["functionResponses": responses]])
        }
    }
    private func carryOut(name: String, arguments: String) async -> String {
        guard !paused else { return "The owner paused the call. Do nothing until they resume." }
        counters[name, default: 0] += 1
        switch PhoneMove.read(name, arguments) {
        case .refused(let why): return "failed. " + why
        case .ignore: return "ok."
        case .reply(let text):
            ReplyHistory.add(text)
            onAnswer?(String(text.prefix(2048)))
            return "ok. The owner got it."
        case .confirm(let question):
            return await consent(question) ? "ok. The owner allows it." : "ok. The owner says no. Don't do it."
        case .hangUp(let quoted):
            if PhoneMove.farewell(quoted, heard: heard) {
                onHangup?()
                return "ok."
            }
            return "failed. The owner didn't ask to end the call."
        case .zoom(let rect):
            guard let image = capture?.latestFrame,
                  let zoom = VisionTools.zoomJPEG(image, rect: rect) else {
                return "failed. That zoom area was not usable."
            }
            sendQuietly(["realtimeInput": ["video": VisionTools.geminiBlob(zoom)]])
            lastFrameSent = now + 2
            return "ok. " + VisionTools.zoomNote(zoom)
        case .look(let seconds):
            try? await Task.sleep(for: .seconds(min(seconds, 10)))
            sendFrame()
            return "ok. A new screen picture follows."
        case .tap(let x, let y):
            lastTap = (x, y)
            return await deliver([.tap(x, y)]) ? "ok." : "failed. The tap didn't arrive."
        case .taps(let points):
            for point in points {
                lastTap = (point.x, point.y)
                guard await deliver([.tap(point.x, point.y)]) else { return "failed. A tap didn't arrive." }
            }
            return "ok."
        case .hold(let x, let y, let seconds):
            lastTap = (x, y)
            let ok = await deliver([.hold(x, y, seconds)])
            if ok { sendFrame() }
            return ok ? "ok." : "failed. The press didn't arrive."
        case .gestures(let gestures):
            let ok = await deliver(gestures)
            if ok { sendFrame() }
            return ok ? "ok." : "failed. It didn't arrive."
        }
    }
    private func deliver(_ gestures: [Gesture]) async -> Bool {
        // Soft pause: the owner is speaking, possibly replacing the plan
        // these gestures came from. Wait for them to finish; if they keep
        // talking past the cap, fail so the model replans on what they
        // actually asked for.
        let deadline = now + 6
        while actionsFrozen, now < deadline, alive, !paused {
            try? await Task.sleep(for: .milliseconds(40))
        }
        guard !actionsFrozen else { return false }
        for gesture in gestures {
            guard !actionsFrozen else { return false }
            guard gesture.valid, alive, !paused, !TakeoverGate.shared.blocksActions, let perform else { return false }
            guard let receipt = try? await perform(gesture), receipt == .sent else { return false }
        }
        onStep?(.success)
        return true
    }
    private func consent(_ question: String) async -> Bool {
        let request = OwnerAsk(["text": question])
        asked = (request.id, nil)
        defer { asked = nil; onAsked?(request) }
        guard await onAsk?(request) == true else { return false }
        let end = now + 90
        while asked?.yes == nil, now < end, active, !paused {
            try? await Task.sleep(for: .milliseconds(40))
        }
        return asked?.yes == true && active
    }

    // MARK: Playback

    private func preparePlayer() {
        guard engine?.isRunning != true else { return }
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: Self.sound)
        guard (try? engine.start()) != nil else { return }
        player.play()
        self.engine = engine
        self.player = player
    }
    private func play(_ raw: Data) {
        guard !paused, let player else { return }
        let count = raw.count / 2
        guard count > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: Self.sound,
                                            frameCapacity: AVAudioFrameCount(count)) else { return }
        buffer.frameLength = buffer.frameCapacity
        var peak: Float = 0
        raw.withUnsafeBytes { bytes in
            let samples = bytes.bindMemory(to: Int16.self)
            for index in 0..<count {
                let value = Float(Int16(littleEndian: samples[index])) / 32768
                buffer.floatChannelData![0][index] = value
                peak = max(peak, abs(value))
            }
        }
        player.scheduleBuffer(buffer, completionHandler: nil)
        let start = max(playUntil, now)
        playUntil = start + Double(count) / Self.sound.sampleRate
        let norm = peak > 0.0001 ? Float(max(0, min(1, (20 * log10(Double(peak)) + 48) / 48))) : 0
        envelope.append((start, norm))
        envelope.removeAll { $0.start < now - 2 }
    }
    private func flushPlayer() {
        envelope.removeAll()
        playUntil = 0
        player?.stop()
        player?.play()
    }

    // MARK: From FlightLive

    /// FlightLive redials a fresh instance after a drop that outlasted
    /// the internal retries; inherit the handle so that session resumes
    /// too, instead of starting over.
    func resume(after previous: any PhoneCall) {
        guard let other = previous as? GeminiLiveCall else { return }
        resumeHandle = other.resumeHandle
        tokenTotal = other.tokenTotal
        lastUsageTotal = other.lastUsageTotal
    }
    func arm() {
        guard alive, !paused else { return }
        microphone.enabled = true
    }
    func changeView(_ revision: UInt64, after time: Double) { sendFrame() }
    func fence() {}
    func setPaused(_ next: Bool) {
        guard paused != next else { return }
        paused = next
        if next {
            microphone.enabled = false
            flushPlayer()
            if let asked { onAsked?(OwnerAsk(["text": "Paused."], id: asked.id)) }
            asked = nil
        } else {
            microphone.enabled = active
            busyAt = now
            sendFrame()
        }
    }
    func say(_ text: String) -> Bool {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard active, !paused, !words.isEmpty, words.utf8.count <= 4000 else { return false }
        busyAt = now
        sendQuietly(["realtimeInput": ["text": words]])
        return true
    }
    func answer(_ id: UUID, _ yes: Bool) {
        guard asked?.id == id, asked?.yes == nil else { return }
        asked?.yes = yes
    }
    func close() {
        closed = true
        active = false
        paused = false
        setupDone = false
        pending.removeAll()
        freezeUntil = 0
        resumeHandle = nil
        microphone.stop()
        frames?.cancel(); frames = nil
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        session?.invalidateAndCancel()
        session = nil
        flushPlayer()
        engine?.stop()
        engine = nil
        player = nil
        capture = nil
    }

    // MARK: Setup

    private static func setupMessage(folds: Bool, handle: String?) -> [String: Any] {
        let instruction = PhoneMove.manual(pixels: false, folds: folds) + SessionMemory.prompt + """

        You hear the owner live and see their screen about once a second. The owner speaks \(SpeechLanguage.current.promptName). Speak replies aloud in that language, briefly. Use the tools to act; after a tool result, look at the newest screen picture before the next step. The faint red grid on pictures marks every 100 of 0-1000; a red crosshair is where your last tap landed.
        """
        let declarations = PhoneMove.tools(pixels: false).map { tool -> [String: Any] in
            ["name": tool["name"] as? String ?? "",
             "description": tool["description"] as? String ?? "",
             "parameters": geminiSchema(tool["parameters"] as? [String: Any] ?? [:])]
        }
        // Empty sessionResumption turns resumption on; with a handle it
        // resumes that session. Compression keeps a long call inside
        // the context window instead of ending it.
        var resumption: [String: Any] = [:]
        if let handle { resumption["handle"] = handle }
        let compression: [String: Any] = [
            "triggerTokens": 16384,
            "slidingWindow": ["targetTokens": 8192],
        ]
        let setup: [String: Any] = [
            "model": "models/" + GeminiChoice.model,
            "generationConfig": ["responseModalities": ["AUDIO"]],
            "systemInstruction": ["parts": [["text": instruction]]],
            "tools": [["functionDeclarations": declarations]],
            "contextWindowCompression": compression,
            "sessionResumption": resumption,
            "inputAudioTranscription": [String: Any](),
            "outputAudioTranscription": [String: Any](),
        ]
        return ["setup": setup]
    }
    /// Gemini's schema dialect wants uppercase type names.
    private static func geminiSchema(_ value: Any) -> Any {
        if var dict = value as? [String: Any] {
            if let type = dict["type"] as? String { dict["type"] = type.uppercased() }
            for key in Array(dict.keys) { dict[key] = geminiSchema(dict[key] as Any) }
            return dict
        }
        if let list = value as? [Any] { return list.map { geminiSchema($0) } }
        return value
    }
}
