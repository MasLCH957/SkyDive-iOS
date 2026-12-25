import AVFAudio
import CoreGraphics
import Foundation
import UIKit

#if !targetEnvironment(simulator)
import CoreImage
import ImageIO
@preconcurrency import ScreenCaptureKit

/// One session, one pair of serial callback queues. Screens and audio never
/// touch storage. Keep the last frame on a still screen, but invalidate it on
/// interrupted capture so a stopped session can't supply a fresh-looking view.
private final class PhoneMedia: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let videoQueue = DispatchQueue(label: "dive.display", qos: .userInitiated)
    let audioQueue = DispatchQueue(label: "dive.voice", qos: .userInteractive)
    private let audio = CaptureAudio()
    private var tape: SessionRecorder?
    private var recorder: SessionRecorder? { lock.withLock { tape } }
    /// Start or stop recording mid-session, following the owner's switch.
    func setRecorder(_ next: SessionRecorder?) { lock.withLock { tape = next } }
    private let fail: (String?, String?) -> Void
    private let lock = NSLock()
    private var sink: ((Data) -> Void)?
    private var current: CGImage?
    private var videoAt = 0.0
    private var audioAt = 0.0
    private var everVideo = false
    private var everAudio = false
    private var peak: Float = 0
    private var changed: (@Sendable () -> Void)?
    private var shown: ScreenPose?
    /// Sizes and turns of the newest frame on a phone that folds.
    private var detail: String?
    var note: String? { lock.withLock { detail } }

    /// How iOS described a frame's shape. Only a phone with two screens needs it.
    private struct Shape {
        var marked = 0
        var content = [CGRect]()
    }
    // Only accessed on videoQueue. A trailing render preserves the last
    // visual change in a burst even if the display goes completely idle.
    private var pending: (CVPixelBuffer, TimeInterval, Shape)?
    /// The newest frame, kept on a phone that folds. The fold may be noticed
    /// after it arrived, and a still screen sends no other.
    private var newest: (CVPixelBuffer, Shape)?
    private var scheduled = false
    private var nextRender = 0.0
    private let renderer = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!

    init(pose: ScreenPose?, recorder: SessionRecorder? = nil, pcm: @escaping (Data) -> Void, fail: @escaping (String?, String?) -> Void) {
        shown = pose
        self.tape = recorder
        sink = pcm
        self.fail = fail
        super.init()
    }
    var pose: ScreenPose? { lock.withLock { shown } }
    /// The phone was folded, opened or turned. Read the newest frame again.
    func follow(_ pose: ScreenPose) {
        lock.withLock { shown = pose }
        videoQueue.async { [self] in
            guard let (pixels, shape) = newest else { return }
            pending = (pixels, now, shape)
            render()
        }
    }

    var latestFrame: CGImage? { lock.withLock { current } }
    var lastFrameAt: Double { lock.withLock { videoAt } }
    var lastAudioAt: Double { lock.withLock { audioAt } }
    var hasVideo: Bool { lock.withLock { everVideo } }
    var hasAudio: Bool { lock.withLock { everAudio } }
    var level: Float { lock.withLock { peak } }
    private var live: Bool { lock.withLock { sink != nil } }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Called on the capture queue after each new frame.
    func watch(_ change: @escaping @Sendable () -> Void) { lock.withLock { changed = change } }

    @discardableResult func invalidate() -> Bool {
        lock.withLock {
            guard sink != nil else { return false }
            sink = nil
            changed = nil
            current = nil
            videoAt = 0
            audioAt = 0
            peak = 0
            return true
        }
    }
    private func finish(_ reason: String?, diagnostic: String? = nil) {
        if invalidate() { fail(reason, diagnostic) }
    }
    // The owner's report may be shared. Keep only a fixed category and code.
    private static func streamDiagnostic(_ error: NSError, domain: String, userStopped: Int) -> String? {
        let screen = error.domain == domain
        if screen && error.code == userStopped { return nil }
        return (screen ? "SCStream " : "other stream error ") + String(error.code)
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let diagnostic = Self.streamDiagnostic(error as NSError, domain: SCStreamErrorDomain,
                                               userStopped: SCStreamError.userStopped.rawValue)
        finish(diagnostic == nil ? nil : L.t("Screen sharing ended. Start again when you're ready.", "屏幕共享已结束。准备好后再重新开始。"),
               diagnostic: diagnostic)
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard live, sample.isValid else { return }
        switch type {
        case .microphone:
            guard sample.dataReadiness == .ready else { return }
            do {
                try audio.process(sample) { data, volume in
                    let destination = lock.withLock { () -> ((Data) -> Void)? in
                        guard let sink else { return nil }
                        audioAt = now
                        everAudio = true
                        // VoiceLight expects a log-normalized level; a raw
                        // linear peak (speech is ~0.05-0.2) leaves the orb still.
                        let norm = volume > 0.0001 ? Float(max(0, min(1, (20 * log10(Double(volume)) + 48) / 48))) : 0
                        peak = max(norm, peak * 0.94)
                        return sink
                    }
                    destination?(data)
                    recorder?.audio(data, at: now)
                }
            } catch {
                finish(L.t("The microphone format changed. Check the input and try again.", "麦克风格式已变化，请检查输入后重试。"))
            }
        case .screen:
            receiveFrame(sample)
        default:
            break
        }
    }

    private func receiveFrame(_ sample: CMSampleBuffer) {
        let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]])?.first
        if let value = info?[.status] as? NSNumber, let status = SCFrameStatus(rawValue: value.intValue) {
            switch status {
            case .idle: return
            case .stopped: finish(nil); return
            case .blank, .suspended:
                pending = nil
                newest = nil
                lock.withLock { current = nil; videoAt = 0 }
                return
            default: break
            }
        }
        guard sample.dataReadiness == .ready, let pixels = sample.imageBuffer else { return }
        let orientation = (info?[.videoOrientation] as? NSNumber)?.uint32Value
        var shape = Shape()
        if pose?.folds == true {
            shape = Self.shape(info, orientation: orientation)
            newest = (pixels, shape)
        } else {
            guard CVPixelBufferGetHeight(pixels) > CVPixelBufferGetWidth(pixels),
                  orientation == nil || orientation == CGImagePropertyOrientation.up.rawValue else {
                finish(L.t("Turn your iPhone upright, then start again.", "把 iPhone 竖直，再重新开始。"))
                return
            }
        }
        let t = now
        pending = (pixels, t, shape)
        guard !scheduled else { return }
        if t >= nextRender {
            render()
        } else {
            scheduled = true
            videoQueue.asyncAfter(deadline: .now() + (nextRender - t)) { [weak self] in self?.render() }
        }
    }

    /// The attached part in use is in points of the frame. Try it with and
    /// without the frame's scale. The screen's own shape decides.
    private static func shape(_ info: [SCStreamFrameInfo: Any]?, orientation: UInt32?) -> Shape {
        var shape = Shape()
        switch orientation.flatMap(CGImagePropertyOrientation.init) {
        case .right: shape.marked = 1
        case .down: shape.marked = 2
        case .left: shape.marked = 3
        default: break
        }
        if let value = info?[.contentRect] {
            let rect = (value as? NSValue)?.cgRectValue ??
                (CFGetTypeID(value as CFTypeRef) == CFDictionaryGetTypeID() ? CGRect(dictionaryRepresentation: value as! CFDictionary) : nil)
            if let rect, rect.width > 0, rect.height > 0 {
                let scale = (info?[.scaleFactor] as? NSNumber)?.doubleValue ?? 1
                shape.content = [rect.applying(CGAffineTransform(scaleX: scale, y: scale)), rect]
            }
        }
        return shape
    }

    /// The lit screen, upright, from whatever part of the frame shows it.
    private func screen(_ image: CIImage, _ shape: Shape, pose: ScreenPose) -> CIImage {
        let size = image.extent.size
        func place(_ part: CGRect) -> CGRect {
            CGRect(x: part.minX, y: size.height - part.maxY, width: part.width, height: part.height)
        }
        let plan = ScreenFit.plan(size, marked: shape.marked, content: shape.content, pose: pose) { part in
            var bytes = [UInt8](repeating: 255, count: 32 * 32 * 4)
            let cut = image.cropped(to: place(part))
            let small = cut.transformed(by: CGAffineTransform(translationX: -cut.extent.minX, y: -cut.extent.minY)
                .concatenating(CGAffineTransform(scaleX: 32 / cut.extent.width, y: 32 / cut.extent.height)))
            renderer.render(small, toBitmap: &bytes, rowBytes: 128, bounds: CGRect(x: 0, y: 0, width: 32, height: 32),
                            format: .RGBA8, colorSpace: space)
            return bytes.enumerated().allSatisfy { $0.offset % 4 == 3 || $0.element < 12 }
        }
        described(ScreenFit.note(size, marked: shape.marked, content: shape.content, plan: plan))
        let turns: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
        let part = image.cropped(to: place(plan.crop).integral).oriented(turns[plan.turn & 3])
        let target = pose.size(within: 1536)
        return part.transformed(by: CGAffineTransform(translationX: -part.extent.minX, y: -part.extent.minY)
            .concatenating(CGAffineTransform(scaleX: target.width / part.extent.width, y: target.height / part.extent.height)))
            .cropped(to: CGRect(origin: .zero, size: target))
    }

    private func described(_ text: String) { lock.withLock { detail = text } }

    private func render() {
        scheduled = false
        guard let (pixels, when, shape) = pending, live else { pending = nil; return }
        pending = nil
        nextRender = now + 1.0 / 24
        // A software CIContext works after a switch to another app, where the
        // system may revoke GPU access. The stream normally scales at source.
        let image = CIImage(cvPixelBuffer: pixels)
        let scaled: CIImage
        if let pose, pose.folds {
            scaled = screen(image, shape, pose: pose)
        } else {
            let ratio = min(1, 1536 / image.extent.height)
            scaled = image.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
        }
        guard let output = renderer.createCGImage(scaled, from: scaled.extent.integral,
                                                   format: .RGBA8, colorSpace: space) else {
            finish(L.t("Couldn’t read the screen. Stop sharing and try again.", "无法读取屏幕。停止共享后重试。"))
            return
        }
        let change = lock.withLock { () -> (@Sendable () -> Void)? in
            guard sink != nil else { return nil }
            current = output
            videoAt = when
            everVideo = true
            return changed
        }
        recorder?.frame(output, at: when)
        change?()
    }
}

/// One instance per deliberate press of Start. Stopping never reopens the
/// picker or switches to the hardware mic outside the system sharing session.
@MainActor final class PhoneCapture: NSObject, SCContentSharingPickerObserver {
    var onReady: (() -> Void)?
    var onEnd: ((String?) -> Void)?
    /// One line about the saved recording, when recording was on.
    var onRecording: ((String) -> Void)?
    var latestFrame: CGImage? { media?.latestFrame }
    var lastFrameAt: TimeInterval { media?.lastFrameAt ?? 0 }
    var lastAudioAt: TimeInterval { media?.lastAudioAt ?? 0 }
    var hasVideo: Bool { media?.hasVideo ?? false }
    var hasAudio: Bool { media?.hasAudio ?? false }
    var level: Float { media?.level ?? 0 }
    func watch(_ change: @escaping @Sendable () -> Void) { media?.watch(change) }
    var size: CGSize {
        guard let image = latestFrame else { return .zero }
        return CGSize(width: image.width, height: image.height)
    }

    private enum Stage { case idle, permission, picker, starting, live, ended }
    private var stage: Stage = .idle
    private let pcm: (Data) -> Void
    private let picker = SCContentSharingPicker.shared
    private var observing = false
    private var media: PhoneMedia?
    private var recorder: SessionRecorder?
    private var capture: SCStream?
    /// When `stream.startCapture()` returned. Watchdog budgets for missing
    /// audio start here, not before a system start that can take seconds.
    private var captureStartedAt: Double?
    private var notices = [NSObjectProtocol]()
    private var watchdog: Task<Void, Never>?
    private var cleanup: Task<Void, Never>?
    private static weak var audioOwner: PhoneCapture?

    /// Set for a phone with two screens. Others stay as they are.
    private(set) var pose: ScreenPose?
    init(pose: ScreenPose? = nil, pcm: @escaping (Data) -> Void) {
        self.pose = pose
        self.pcm = pcm
        super.init()
    }
    func follow(_ pose: ScreenPose) {
        self.pose = pose
        media?.follow(pose)
    }
    /// What iOS shares on this phone, for the report. Numbers only.
    private var content: String?
    private var lastFrame: String?
    private var streamError: String?
    /// Whether each track ever produced a sample before capture ended.
    private var trackNote = ""
    var note: String? {
        var parts = [String]()
        if let content {
            parts.append(content)
            if let frame = media?.note ?? lastFrame { parts.append("frame " + frame) }
        }
        if !trackNote.isEmpty {
            parts.append(trackNote)
        } else if let media {
            // Called before terminate() (FlightLive reads the note first), so
            // read the live track flags instead of waiting for the snapshot.
            parts.append("tracks frame=\(media.hasVideo ? 1:0) audio=\(media.hasAudio ? 1:0)")
        }
        if let streamError { parts.append(streamError) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    func present() {
        guard stage == .idle else { return }
        DevLog.add("capture: present")
        stage = .permission
        Task { @MainActor [weak self] in
            let granted = await AVAudioApplication.requestRecordPermission()
            guard let self, stage == .permission else { return }
            guard granted else {
                let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "SkyDive"
                end(L.t("Allow Microphone in Settings → Apps → \(name).", "在设置 → App → \(name) 中允许麦克风。"))
                return
            }
            guard UIApplication.shared.applicationState != .background else {
                end(L.t("Return to the app to start sharing.", "回到应用开始共享。"))
                return
            }
            guard picker.isAvailable else { end(L.t("End any other screen sharing session and try again.", "结束其他屏幕共享会话后重试。")); return }
            stage = .picker
            picker.add(self)
            observing = true
            var settings = SCContentSharingPickerConfiguration()
            settings.showsMicrophoneControl = true
            picker.defaultConfiguration = settings
            picker.isActive = true
            picker.present(using: .display)
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor [weak self] in
            if self?.stage == .picker { DevLog.add("capture: picker cancelled"); self?.end(nil) }
        }
    }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor [weak self] in
            DevLog.add("capture: picker failed \((error as NSError).domain) \((error as NSError).code)")
            self?.end(L.t("Couldn’t open screen sharing. Please try again.", "无法打开屏幕共享，请重试。"))
        }
    }
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter,
                                          for stream: SCStream?) {
        Task { @MainActor [weak self] in
            guard let self, observing, stage != .ended else { return }
            guard filter.style == .display else { DevLog.add("capture: rejected not-whole-display"); end(L.t("Choose Share Entire Screen to control other apps.", "选择共享整个屏幕，才能控制其他应用。")); return }
            guard filter.isMicrophoneEnabled else { DevLog.add("capture: rejected microphone-off"); end(L.t("Turn on Microphone in the sharing panel and try again.", "在共享面板中打开麦克风后重试。")); return }
            guard stage == .picker else { return }
            DevLog.add("capture: filter accepted")
            stage = .starting
            await start(filter)
        }
    }

    private func start(_ filter: SCContentFilter) async {
        do {
            let session = AVAudioSession.sharedInstance()
            // Music and videos keep playing, and starting one doesn't end the call.
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
            Self.audioOwner = self
            observeInterruptions()
            let config = SCStreamConfiguration()
            config.capturesAudio = false
            let points = filter.contentRect.size
            // Set for every orientation: the report needs the shared size on
            // portrait phones too, not only for folds and landscape.
            if points.width > 0, points.height > 0 {
                content = "\(Int(points.width.rounded()))x\(Int(points.height.rounded())) at \(filter.pointPixelScale)x"
            }
            if pose?.folds == true {
                // Which screen this describes isn't certain, and the other one
                // may light up later. Take whole frames and find it in them.
            } else if points.width > 0, points.height > 0 {
                guard points.height > points.width else { end(L.t("Turn your iPhone upright and try again.", "把 iPhone 竖直后重试。")); return }
                let scale = min(max(1, CGFloat(filter.pointPixelScale)), 1536 / points.height)
                config.width = max(2, Int((points.width * scale / 2).rounded()) * 2)
                config.height = max(2, Int((points.height * scale / 2).rounded()) * 2)
            }
            let tape = RecordChoice.enabled ? SessionRecorder() : nil
            recorder = tape
            let output = PhoneMedia(pose: pose, recorder: tape, pcm: pcm) { [weak self] message, diagnostic in
                Task { @MainActor in
                    guard let self, self.stage != .ended else { return }
                    self.streamError = diagnostic
                    self.end(message)
                }
            }
            let stream = SCStream(filter: filter, configuration: config, delegate: output)
            media = output
            capture = stream
            try stream.addStreamOutput(output, type: .microphone, sampleHandlerQueue: output.audioQueue)
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.videoQueue)
            let requested = ProcessInfo.processInfo.systemUptime
            captureStartedAt = nil
            watchdog = Task { @MainActor [weak self] in
                var unavailableSince: TimeInterval?
                var microphone = MicWatch()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard let self, !Task.isCancelled, stage != .ended else { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    if stage == .live && !stream.isCapturing { end(nil); return }
                    // During an app switch iOS may suspend the display briefly.
                    // The sink drops its old frame immediately. Allow recovery
                    // without relying on new frames while the display is idle.
                    if stage == .live && latestFrame == nil {
                        if unavailableSince == nil { unavailableSince = now }
                    } else {
                        unavailableSince = nil
                    }
                    // Folding switches one screen off and the other on.
                    let gap: TimeInterval = pose?.folds == true ? 6 : 2
                    // Before capture starts, 20 s bounds a hung startCapture()
                    // (real starts were measured at 9.3-9.5 s); after it starts,
                    // the ready window runs from that moment, so a slow system
                    // start cannot eat the waiting time.
                    let anchor = max(requested, captureStartedAt ?? requested)
                    if stage == .starting && now - anchor > 20 {
                        end(L.t("Couldn’t start sharing. Check your microphone and try again.", "无法开始共享。检查麦克风后重试。"))
                        return
                    }
                    if now - (unavailableSince ?? now) > gap {
                        end(L.t("Screen sharing paused. Return to the app and try again.", "屏幕共享已暂停。回到应用后重试。"))
                        return
                    }
                    if stage == .live {
                        // The record switch works mid-session too: turning
                        // it on starts a recording now, off saves it now.
                        if RecordChoice.enabled, recorder == nil {
                            let tape = SessionRecorder()
                            recorder = tape
                            media?.setRecorder(tape)
                        } else if !RecordChoice.enabled, let tape = recorder {
                            recorder = nil
                            media?.setRecorder(nil)
                            let report = onRecording
                            tape.finish { line in Task { @MainActor in report?(line) } }
                        }
                        switch microphone.step(at: now, lastAudio: lastAudioAt) {
                        case .fine: break
                        case .reclaim: Self.reclaim()
                        case .lost:
                            end(L.t("Another app kept the microphone, so the call ended. Start again when it’s free.", "另一个应用占用了麦克风，通话已结束。等它空闲后再重新开始。"))
                            return
                        }
                    } else if let began = captureStartedAt, now - max(began, lastAudioAt) > 6 {
                        end(L.t("No microphone audio. Close other screen viewers and try again.", "没有麦克风声音。关闭其他屏幕查看应用后重试。"))
                        return
                    }
                }
            }
            try await stream.startCapture()
            guard stage == .starting else { try? await stream.stopCapture(); return }
            captureStartedAt = ProcessInfo.processInfo.systemUptime
            DevLog.add("capture: stream started")
            while stage == .starting {
                if latestFrame != nil && lastAudioAt > 0 {
                    stage = .live
                    DevLog.add("capture: ready frame=1 audio=1")
                    onReady?()
                    return
                }
                try await Task.sleep(for: .milliseconds(40))
            }
        } catch {
            if stage != .ended { end(L.t("Couldn’t start sharing. Check your microphone and try again.", "无法开始共享。检查麦克风后重试。")) }
        }
    }

    /// Off the main thread, because iOS may take a moment to answer.
    private static func reclaim() {
        Task.detached(priority: .userInitiated) { try? AVAudioSession.sharedInstance().setActive(true) }
    }

    private func observeInterruptions() {
        let center = NotificationCenter.default
        notices.append(center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification,
                                           object: nil, queue: .main) { [weak self] _ in
            // The watchdog keeps trying. A phone call can last, so it gives up.
            Task { @MainActor in if self?.stage != .ended { Self.reclaim() } }
        })
        notices.append(center.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
                                           object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.end(L.t("Your iPhone locked, so the call ended. Start again when you’re ready.", "你的 iPhone 锁定了，通话已结束。准备好后再重新开始。")) }
        })
    }

    private func end(_ reason: String?) {
        guard stage != .ended else { return }
        let tracks = media.map { " frame=\($0.lastFrameAt > 0 ? 1:0) audio=\($0.lastAudioAt > 0 ? 1:0)" } ?? ""
        DevLog.add("capture: end reason=\(reason ?? "none")\(tracks)")
        let notify = onEnd
        terminate()
        notify?(reason)
    }

    private func terminate() {
        guard stage != .ended else { return }
        stage = .ended
        onEnd = nil
        onReady = nil
        if let media {
            lastFrame = media.note
            // Kept for the report: tells a missing microphone apart from a
            // missing picture when sharing fails before becoming ready.
            trackNote = "tracks frame=\(media.hasVideo ? 1:0) audio=\(media.hasAudio ? 1:0)"
        }
        if let recorder {
            let report = onRecording
            recorder.finish { line in Task { @MainActor in report?(line) } }
            self.recorder = nil
        }
        media?.invalidate()
        media = nil
        captureStartedAt = nil
        watchdog?.cancel()
        watchdog = nil
        for notice in notices { NotificationCenter.default.removeObserver(notice) }
        notices.removeAll()
        if observing {
            observing = false
            picker.remove(self)
            picker.isActive = false
        }
        let stream = capture
        capture = nil
        cleanup = Task { @MainActor [self] in
            if let stream { try? await stream.stopCapture() }
            if Self.audioOwner === self {
                Self.audioOwner = nil
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    func stop() async {
        terminate()
        await cleanup?.value
    }
}
#else
@MainActor final class PhoneCapture: NSObject {
    var onReady: (() -> Void)?
    var onEnd: ((String?) -> Void)?
    var onRecording: ((String) -> Void)?
    let latestFrame: CGImage? = nil
    let lastFrameAt: TimeInterval = 0
    let lastAudioAt: TimeInterval = 0
    let level: Float = 0
    let size: CGSize = .zero
    let pose: ScreenPose? = nil
    let note: String? = nil
    init(pose: ScreenPose? = nil, pcm: @escaping (Data) -> Void) { super.init() }
    func follow(_ pose: ScreenPose) {}
    func watch(_ change: @escaping @Sendable () -> Void) {}
    func present() { onEnd?(L.t("Use a physical iPhone to share the screen and microphone.", "请使用真机 iPhone 共享屏幕和麦克风。")) }
    func stop() async { onReady = nil; onEnd = nil }
}
#endif
