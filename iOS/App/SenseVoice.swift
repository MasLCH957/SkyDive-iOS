import CryptoKit
import Foundation
import SherpaOnnx

/// SenseVoice offline ears (optional, off by default).
///
/// Speech recognition runs entirely on this phone with sherpa-onnx
/// (k2-fsa, Apache-2.0) and the SenseVoice-Small int8 model
/// (FunAudioLLM, Apache-2.0; ONNX export by csukuangfj for sherpa-onnx).
/// The model is NOT bundled in the app: the owner downloads it once in
/// Settings -> Voice (about 240 MB) and can delete it there. Only the
/// transcript leaves the phone, to the owner's configured API model,
/// exactly like the iOS-recognition path.
enum SenseModel {
    struct File: Sendable {
        let name: String
        let url: URL
        let bytes: Int64
        /// SHA-256 hex, when a reliable published value exists.
        let sha256: String?
    }

    /// Pinned upstream revision of
    /// csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17
    /// (the sherpa-onnx SenseVoice export). Hashes are the upstream
    /// LFS SHA-256 values for that revision.
    static let files: [File] = [
        File(name: "model.int8.onnx",
             url: URL(string: "https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/2365baeacb507f821a0c8120fcee3d484dba7a07/model.int8.onnx")!,
             bytes: 239_233_841,
             sha256: "c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51"),
        File(name: "tokens.txt",
             url: URL(string: "https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/2365baeacb507f821a0c8120fcee3d484dba7a07/tokens.txt")!,
             bytes: 315_894,
             sha256: "f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc"),
    ]

    static var totalBytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SenseVoice", isDirectory: true)
    }

    static func path(_ file: File) -> URL {
        directory.appendingPathComponent(file.name)
    }

    /// Installed means every file is present at its exact expected size.
    /// (Content hashes are verified at download time.)
    static var installed: Bool {
        files.allSatisfy { file in
            let attrs = try? FileManager.default.attributesOfItem(atPath: path(file).path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? -1
            return size == file.bytes
        }
    }

    static var diskBytes: Int64 {
        files.reduce(0) { sum, file in
            let attrs = try? FileManager.default.attributesOfItem(atPath: path(file).path)
            return sum + ((attrs?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    static func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Downloads the SenseVoice model files one by one with progress,
/// size + SHA-256 verification, cancel and delete. Nothing is kept
/// unless every file verifies.
@MainActor final class SenseModelStore: ObservableObject {
    static let shared = SenseModelStore()

    enum State: Equatable {
        case missing
        case downloading(fraction: Double, file: String)
        case verifying
        case installed
        case failed(String)
    }

    @Published private(set) var state: State
    private var task: URLSessionDownloadTask?
    private var session: URLSession?
    private var delegate: DownloadDelegate?
    private var queue: [SenseModel.File] = []
    private var doneBytes: Int64 = 0
    private var current: SenseModel.File?

    private init() {
        state = SenseModel.installed ? .installed : .missing
    }

    func refresh() {
        if case .downloading = state { return }
        if case .verifying = state { return }
        state = SenseModel.installed ? .installed : .missing
    }

    func download() {
        guard task == nil else { return }
        do {
            try FileManager.default.createDirectory(
                at: SenseModel.directory, withIntermediateDirectories: true)
        } catch {
            state = .failed("Couldn't create the model folder.")
            return
        }
        queue = SenseModel.files
        doneBytes = 0
        next()
    }

    func cancel() {
        task?.cancel()
        task = nil
        queue = []
        current = nil
        SenseModel.remove()
        state = .missing
    }

    func delete() {
        cancel()
        SenseModel.remove()
        state = .missing
    }

    private func next() {
        guard let file = queue.first else {
            task = nil
            current = nil
            state = SenseModel.installed ? .installed
                : .failed("The model download didn't finish. Try again on Wi-Fi.")
            return
        }
        current = file
        state = .downloading(fraction: fraction(received: 0), file: file.name)
        let delegate = DownloadDelegate()
        self.delegate = delegate
        delegate.onProgress = { [weak self] received in
            Task { @MainActor [weak self] in
                guard let self, let current = self.current else { return }
                self.state = .downloading(fraction: self.fraction(received: received),
                                           file: current.name)
            }
        }
        delegate.onFinish = { [weak self] location, error in
            Task { @MainActor [weak self] in
                self?.finish(file: file, location: location, error: error)
            }
        }
        let session = URLSession(configuration: .default, delegate: delegate,
                                 delegateQueue: nil)
        self.session = session
        let task = session.downloadTask(with: file.url)
        self.task = task
        task.resume()
    }

    private func fraction(received: Int64) -> Double {
        let total = Double(SenseModel.totalBytes)
        guard total > 0 else { return 0 }
        return min(1, Double(doneBytes + received) / total)
    }

    private func finish(file: SenseModel.File, location: URL?, error: Error?) {
        session?.finishTasksAndInvalidate()
        session = nil
        task = nil
        if let error {
            if (error as NSError).code == NSURLErrorCancelled { return }
            SenseModel.remove()
            state = .failed("Download failed: \(error.localizedDescription)")
            return
        }
        guard let location else {
            SenseModel.remove()
            state = .failed("Download failed. Try again on Wi-Fi.")
            return
        }
        state = .verifying
        // Verify off the main actor; the model file is about 240 MB.
        Task.detached(priority: .utility) {
            let ok = Self.verify(file: file, at: location)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if ok {
                    self.doneBytes += file.bytes
                    self.queue.removeFirst()
                    self.next()
                } else {
                    SenseModel.remove()
                    self.state = .failed(
                        "The downloaded \(file.name) didn't verify. It was deleted; try again on Wi-Fi.")
                }
            }
        }
    }

    private nonisolated static func verify(file: SenseModel.File, at location: URL) -> Bool {
        let attrs = try? FileManager.default.attributesOfItem(atPath: location.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? -1
        guard size == file.bytes else { return false }
        if let expected = file.sha256 {
            guard let actual = try? SenseModel.sha256(of: location),
                  actual == expected else { return false }
        }
        let destination = SenseModel.path(file)
        try? FileManager.default.removeItem(at: destination)
        do {
            try FileManager.default.moveItem(at: location, to: destination)
            return true
        } catch {
            return false
        }
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    var onProgress: ((Int64) -> Void)?
    var onFinish: ((URL?, Error?) -> Void)?

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        onProgress?(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // The temporary file is deleted when this returns, so move it
        // somewhere stable first and hand that path on.
        let kept = FileManager.default.temporaryDirectory
            .appendingPathComponent("sensevoice-\(UUID().uuidString).part")
        do {
            try FileManager.default.moveItem(at: location, to: kept)
            onFinish?(kept, nil)
        } catch {
            onFinish?(nil, error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        if let error { onFinish?(nil, error) }
    }
}

/// The ears interface RouterCall drives, whichever recognizer is behind it.
protocol EarsBox: AnyObject {
    var mayRetry: Bool { get }
    func open() async throws
    func next() async throws -> RouterEars.Words?
    func send(_ sound: Data)
    func close()
}

extension RouterEars: EarsBox {}

/// SenseVoice ears: energy VAD segments the microphone stream and the
/// offline model re-decodes the growing segment about once a second
/// (pseudo-streaming partials), then once more when speech ends.
/// Chinese first; the model also handles English/Japanese/Korean/Cantonese.
final class SenseEars: EarsBox, @unchecked Sendable {
    private(set) var mayRetry = true
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "flight.sensevoice", qos: .userInitiated)
    private var recognizer: SherpaOnnxOfflineRecognizer?
    private var buffer = [RouterEars.Words]()
    private var waiting: CheckedContinuation<RouterEars.Words?, Error>?
    private var closed = false

    // VAD state, touched only on `queue`.
    private var segment: [Float] = []
    private var preRoll: [Float] = []
    private var speaking = false
    private var quietSamples = 0
    private var noiseFloor: Float = 0.004
    private var sincePartial = 0
    private var decoding = false
    private var lastPartial = ""

    private static let sampleRate = 16_000
    /// End a sentence after about 0.75 s of quiet.
    private static let quietLimit = 12_000
    /// Re-decode the growing segment about every 0.9 s for partials.
    private static let partialEvery = 14_400
    /// Force-finish very long speech so one segment can't grow forever.
    private static let segmentLimit = 16_000 * 20

    func open() async throws {
        guard SenseModel.installed else {
            mayRetry = false
            throw GlideError.account(
                "SenseVoice model isn't downloaded. Open Settings, under Voice, download it (about 240 MB, Wi-Fi recommended), or switch back to iOS speech.")
        }
        let model = SenseModel.path(SenseModel.files[0]).path
        let tokens = SenseModel.path(SenseModel.files[1]).path
        let recognizer = await withCheckedContinuation { reply in
            queue.async {
                let sense = sherpaOnnxOfflineSenseVoiceModelConfig(
                    model: model, language: SpeechLanguage.current.senseCode,
                    useInverseTextNormalization: true)
                let modelConfig = sherpaOnnxOfflineModelConfig(
                    tokens: tokens, numThreads: 2, debug: 0, senseVoice: sense)
                let feat = sherpaOnnxFeatureConfig(sampleRate: Self.sampleRate,
                                                   featureDim: 80)
                var config = sherpaOnnxOfflineRecognizerConfig(
                    featConfig: feat, modelConfig: modelConfig)
                reply.resume(returning: SherpaOnnxOfflineRecognizer(config: &config))
            }
        }
        lock.withLock { self.recognizer = recognizer }
    }

    func send(_ sound: Data) {
        guard sound.count >= 2 else { return }
        var samples = [Float]()
        samples.reserveCapacity(sound.count / 2)
        sound.withUnsafeBytes { raw in
            for sample in raw.bindMemory(to: Int16.self) {
                // Same lift the iOS recognizer gets; the shared
                // microphone arrives quiet.
                let lifted = Float(Int16(littleEndian: sample)) / 32768 * 4
                samples.append(max(-1, min(1, lifted)))
            }
        }
        queue.async { [weak self] in self?.ingest(samples) }
    }

    private func ingest(_ samples: [Float]) {
        let isClosed = lock.withLock { closed }
        guard !isClosed else { return }
        var rms: Float = 0
        for sample in samples { rms += sample * sample }
        rms = samples.isEmpty ? 0 : sqrt(rms / Float(samples.count))

        if !speaking {
            // Track the room's noise floor while nobody is talking.
            noiseFloor = noiseFloor * 0.95 + min(rms, 0.05) * 0.05
            preRoll.append(contentsOf: samples)
            if preRoll.count > 4_800 { preRoll.removeFirst(preRoll.count - 4_800) }
            let threshold = max(Float(0.015), noiseFloor * 3)
            guard rms > threshold else { return }
            speaking = true
            quietSamples = 0
            sincePartial = 0
            lastPartial = ""
            segment = preRoll
            preRoll = []
            return
        }

        segment.append(contentsOf: samples)
        sincePartial += samples.count
        let threshold = max(Float(0.010), noiseFloor * 2)
        if rms > threshold {
            quietSamples = 0
        } else {
            quietSamples += samples.count
        }
        if quietSamples >= Self.quietLimit || segment.count >= Self.segmentLimit {
            finishSegment()
        } else if sincePartial >= Self.partialEvery {
            sincePartial = 0
            decodePartial()
        }
    }

    private func decodePartial() {
        guard !decoding, segment.count > Self.sampleRate / 2 else { return }
        decoding = true
        let samples = segment
        // Already on `queue`; decode inline so segments stay ordered.
        let text = decode(samples)
        decoding = false
        guard !text.isEmpty, text != lastPartial else { return }
        lastPartial = text
        emit(RouterEars.Words(text: text, final: false, finished: 0.6))
    }

    private func finishSegment() {
        let samples = segment
        segment = []
        speaking = false
        quietSamples = 0
        sincePartial = 0
        lastPartial = ""
        guard samples.count > Self.sampleRate / 4 else { return }
        let text = decode(samples)
        guard !text.isEmpty else { return }
        emit(RouterEars.Words(text: text, final: true, finished: 1))
    }

    private func decode(_ samples: [Float]) -> String {
        let recognizer = lock.withLock { self.recognizer }
        guard let recognizer else { return "" }
        let result = recognizer.decode(samples: samples, sampleRate: Self.sampleRate)
        return Self.plainText(result.text)
    }

    /// SenseVoice prefixes language/emotion/event tags like
    /// `<|zh|><|NEUTRAL|><|Speech|>`; keep only the words.
    static func plainText(_ raw: String) -> String {
        var text = raw
        while let open = text.range(of: "<|"),
              let close = text.range(of: "|>", range: open.upperBound..<text.endIndex) {
            text.removeSubrange(open.lowerBound..<close.upperBound)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func next() async throws -> RouterEars.Words? {
        try await withCheckedThrowingContinuation { reply in
            lock.withLock {
                if !buffer.isEmpty { reply.resume(returning: buffer.removeFirst()) }
                else if closed { reply.resume(returning: nil) }
                else { waiting = reply }
            }
        }
    }

    private func emit(_ words: RouterEars.Words) {
        lock.withLock {
            if let waiting { self.waiting = nil; waiting.resume(returning: words) }
            else { buffer.append(words) }
        }
    }

    func close() {
        lock.withLock {
            closed = true
            recognizer = nil
            if let waiting { self.waiting = nil; waiting.resume(returning: nil) }
        }
        queue.async { [weak self] in
            self?.segment = []
            self?.preRoll = []
            self?.speaking = false
        }
    }
}
