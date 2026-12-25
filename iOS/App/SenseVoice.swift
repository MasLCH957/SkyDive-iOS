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

    /// Partial download for `file`, kept across pause / failure / relaunch
    /// so a later download can resume it with a Range request. A `.part`
    /// file is never trusted: it only becomes the real file after the
    /// exact-size + SHA-256 check in `SenseModelStore.verify`.
    static func partPath(_ file: File) -> URL {
        directory.appendingPathComponent(file.name + ".part")
    }

    static func sizeOnDisk(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? -1
    }

    /// Installed means every file is present at its exact expected size.
    /// (Content hashes are verified at download time.)
    static var installed: Bool {
        files.allSatisfy { file in sizeOnDisk(path(file)) == file.bytes }
    }

    static var diskBytes: Int64 {
        files.reduce(0) { sum, file in
            sum + max(0, sizeOnDisk(path(file)))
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
/// size + SHA-256 verification, pause/resume and delete.
///
/// Resume strategy: self-managed Range requests appending to a `.part`
/// file in Application Support, rather than URLSession resume data.
/// The Hugging Face URL redirects to a signed CDN URL; resume data pins
/// that redirect target (and a system temp file), so an expired
/// signature or a purged temp file makes the blob useless. A Range
/// request instead starts again from the stable pinned-revision URL,
/// gets a fresh redirect/signature every attempt, and the `.part` file
/// survives pause, failure and app relaunch. If the server ignores the
/// Range header (200 instead of 206) the partial is truncated and that
/// same response is written from byte zero; a 416 or a mismatched
/// Content-Range deletes the partial and retries once from scratch.
/// Nothing is kept as installed unless every file verifies; a
/// verification failure deletes everything, partials included.
@MainActor final class SenseModelStore: ObservableObject {
    static let shared = SenseModelStore()

    enum State: Equatable {
        case missing
        case downloading(fraction: Double, file: String)
        /// Stopped (paused by the owner, or interrupted by an error) with
        /// bytes kept on disk; `download()` / `resume()` continues from
        /// them instead of starting over. `lastError` says why it
        /// stopped when the stop was not the owner's choice.
        case paused(fraction: Double, file: String)
        case verifying
        case installed
        case failed(String)
    }

    @Published private(set) var state: State
    /// Why the download last stopped without finishing, if it did.
    /// Set together with `.paused` (resumable) or `.failed` (not).
    @Published private(set) var lastError: String?
    /// Live detail for the settings row: connecting / MB / speed, so a
    /// stalled connection is visible instead of a frozen 0%.
    @Published private(set) var detail: String = ""
    private var watchdog: Task<Void, Never>?
    private var lastByteAt: Date = .distantPast
    private var lastByteCount: Int64 = 0
    private var speedSamples: [(Date, Int64)] = []
    /// 0 = Hugging Face, 1 = hf-mirror fallback (same pinned path).
    private var sourceIndex: Int = 0

    private var task: URLSessionDataTask?
    private var session: URLSession?
    private var delegate: RangeDownloadDelegate?
    private var queue: [SenseModel.File] = []
    private var current: SenseModel.File?
    /// Bumped on every start / pause / delete so callbacks from a
    /// superseded attempt cannot overwrite newer state.
    private var generation: Int = 0
    /// One from-scratch retry per file when the server rejects our
    /// Range offset; a second rejection is reported, not looped on.
    private var freshRetried: Bool = false
    /// A detached verification is still hashing/moving a file. New
    /// downloads wait for it, so two attempts never touch the same
    /// `.part` path at once.
    private var verifyInFlight: Bool = false
    /// Owner paused while verifying: keep the verified file, then stop
    /// before the next one instead of racing the detached verify.
    private var pauseAfterVerify: Bool = false

    private init() {
        if SenseModel.installed {
            state = .installed
        } else if let info = Self.resumableInfo() {
            state = .paused(fraction: info.fraction, file: info.file)
        } else {
            state = .missing
        }
    }

    /// True when bytes are kept on disk and `resume()` would continue
    /// from them rather than start over.
    var canResume: Bool {
        if case .paused = state { return true }
        return false
    }

    /// Bytes already on disk toward the model: verified files plus the
    /// current partial. For a "paused at X MB" style settings row.
    var downloadedBytes: Int64 {
        if SenseModel.installed { return SenseModel.totalBytes }
        return Self.resumableInfo()?.downloaded ?? 0
    }

    func refresh() {
        if case .downloading = state { return }
        if case .verifying = state { return }
        if SenseModel.installed {
            lastError = nil
            state = .installed
        } else if let info = Self.resumableInfo() {
            // Recompute from disk: the partial may have grown a little
            // between tapping pause and the task actually stopping.
            state = .paused(fraction: info.fraction, file: info.file)
        } else if case .failed = state {
            return // Keep the failure message until the owner retries.
        } else {
            state = .missing
        }
    }

    /// Start, or resume from whatever partial bytes are on disk.
    func download() {
        guard task == nil else { return }
        if verifyInFlight {
            state = .verifying
            return
        }
        if case .verifying = state { return }
        if SenseModel.installed {
            state = .installed
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: SenseModel.directory, withIntermediateDirectories: true)
            // 240 MB of re-downloadable model does not belong in backups.
            var directory = SenseModel.directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? directory.setResourceValues(values)
        } catch {
            state = .failed("Couldn't create the model folder.")
            return
        }
        generation += 1
        lastError = nil
        sourceIndex = 0
        detail = "Connecting…"
        queue = SenseModel.files
        freshRetried = false
        next(generation: generation)
    }

    /// Continue a paused / interrupted download. Same as `download()`;
    /// named for the settings row that offers it.
    func resume() {
        download()
    }

    /// Pause: stop the transfer but keep every downloaded byte so
    /// `resume()` continues where this left off. Use `delete()` to
    /// throw the bytes away.
    func cancel() {
        if case .downloading = state {
            stopTask()
            lastError = nil
            if let info = Self.resumableInfo() {
                state = .paused(fraction: info.fraction, file: info.file)
            } else {
                state = .missing
            }
        } else if case .verifying = state {
            // Let the current file finish verifying (it is only kept
            // if it passes), then pause before the next file.
            pauseAfterVerify = true
        }
        // Paused / missing / installed / failed: nothing to pause.
    }

    func delete() {
        stopTask()
        generation += 1
        pauseAfterVerify = false
        queue = []
        current = nil
        lastError = nil
        SenseModel.remove()
        state = .missing
    }

    private func stopTask() {
        watchdog?.cancel(); watchdog = nil
        generation += 1
        delegate?.invalidate()
        task?.cancel()
        session?.finishTasksAndInvalidate()
        delegate = nil
        task = nil
        session = nil
        queue = []
        current = nil
    }

    private func next(generation gen: Int) {
        while let file = queue.first {
            let installedSize = SenseModel.sizeOnDisk(SenseModel.path(file))
            if installedSize == file.bytes {
                // Verified in an earlier run; only its presence at the
                // exact size is trusted, exactly like `installed`.
                queue.removeFirst()
                continue
            }
            if installedSize >= 0 {
                // A wrong-size file at the final path can only be
                // debris; it was never verified into place.
                try? FileManager.default.removeItem(at: SenseModel.path(file))
            }
            current = file
            freshRetried = false
            start(file: file, generation: gen)
            return
        }
        current = nil
        state = SenseModel.installed ? .installed
            : .failed("The model download didn't finish. Try again on Wi-Fi.")
    }

    private func start(file: SenseModel.File, generation gen: Int) {
        let part = SenseModel.partPath(file)
        var offset: Int64 = max(0, SenseModel.sizeOnDisk(part))
        if offset > file.bytes {
            // Longer than the pinned file can ever be: not a prefix of
            // it, so it cannot be resumed.
            try? FileManager.default.removeItem(at: part)
            offset = 0
        }
        if offset == file.bytes {
            // A previous run got every byte but stopped before
            // verifying; verify now instead of re-downloading.
            verifyPart(file: file, generation: gen)
            return
        }
        if !FileManager.default.fileExists(atPath: part.path) {
            FileManager.default.createFile(atPath: part.path, contents: nil)
        }
        let handle: FileHandle
        do {
            handle = try FileHandle(forWritingTo: part)
            _ = try handle.seekToEnd()
        } catch {
            pauseOrFail("Couldn't write the model file: \(error.localizedDescription)")
            return
        }
        state = .downloading(fraction: fraction(current: file, received: offset),
                              file: file.name)
        let delegate = RangeDownloadDelegate(file: file, offset: offset, handle: handle)
        self.delegate = delegate
        delegate.onProgress = { [weak self] received in
            Task { @MainActor [weak self] in
                guard let self, gen == self.generation,
                      self.current?.name == file.name else { return }
                self.noteProgress(file: file, received: received)
                self.state = .downloading(
                    fraction: self.fraction(current: file, received: received),
                    file: file.name)
            }
        }
        delegate.onFinish = { [weak self] outcome, error in
            Task { @MainActor [weak self] in
                self?.finish(file: file, generation: gen,
                             outcome: outcome, error: error)
            }
        }
        var request = URLRequest(url: Self.sourceURL(file, index: sourceIndex))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        // Ranges are byte offsets into the raw file; never let a
        // content-encoding transform change what the bytes mean.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if offset > 0 {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        }
        let session = URLSession(configuration: .default, delegate: delegate,
                                 delegateQueue: nil)
        self.session = session
        let task = session.dataTask(with: request)
        self.task = task
        lastByteAt = Date()
        lastByteCount = offset
        speedSamples = [(Date(), offset)]
        detail = offset > 0 ? "Resuming…" : "Connecting…"
        task.resume()
        startWatchdog(file: file, generation: gen)
    }

    static func sourceURL(_ file: SenseModel.File, index: Int) -> URL {
        guard index > 0,
              var parts = URLComponents(url: file.url, resolvingAgainstBaseURL: false)
        else { return file.url }
        parts.host = "hf-mirror.com"
        return parts.url ?? file.url
    }

    private func noteProgress(file: SenseModel.File, received: Int64) {
        let now = Date()
        if received > lastByteCount { lastByteAt = now }
        lastByteCount = received
        speedSamples.append((now, received))
        speedSamples.removeAll { now.timeIntervalSince($0.0) > 5 }
        var speedText = ""
        if let first = speedSamples.first, speedSamples.count > 1 {
            let seconds = now.timeIntervalSince(first.0)
            if seconds > 0.5 {
                let mbps = Double(received - first.1) / seconds / 1_000_000
                speedText = String(format: " · %.1f MB/s", mbps)
            }
        }
        let doneMB = Double(downloadedBytes) / 1_000_000
        detail = String(format: "%.1f MB%@", doneMB, speedText)
    }

    /// A connection that delivers no bytes for 25 s is reported, not
    /// left at a frozen 0%. First stall retries via the mirror host;
    /// a second stall stops with an explicit network hint (Hugging
    /// Face is often unreachable without a proxy, and LocalDevVPN
    /// displaces the owner's proxy VPN while it is connected).
    private func startWatchdog(file: SenseModel.File, generation gen: Int) {
        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, gen == self.generation, self.task != nil else { return }
                let idle = Date().timeIntervalSince(self.lastByteAt)
                if idle > 10, self.detail == "Connecting…" || self.detail == "Resuming…" {
                    self.detail = "Still connecting… check network / proxy"
                }
                guard idle >= 25 else { continue }
                if self.sourceIndex == 0 {
                    self.sourceIndex = 1
                    self.detail = "No data from Hugging Face; trying mirror…"
                    self.generation += 1
                    let keepGeneration = self.generation
                    self.delegate?.invalidate()
                    self.task?.cancel()
                    self.session?.finishTasksAndInvalidate()
                    self.delegate = nil; self.task = nil; self.session = nil
                    self.start(file: file, generation: keepGeneration)
                    return
                }
                self.stopTask()
                self.detail = ""
                self.pauseOrFail("No data received for 25 seconds. Hugging Face may be unreachable on this network — check Wi-Fi/proxy (LocalDevVPN replaces your proxy VPN while connected), then resume. Your progress is kept.")
                return
            }
        }
    }

    private func fraction(current file: SenseModel.File, received: Int64) -> Double {
        let total = Double(SenseModel.totalBytes)
        guard total > 0 else { return 0 }
        var done: Int64 = 0
        for other in SenseModel.files where other.name != file.name {
            if SenseModel.sizeOnDisk(SenseModel.path(other)) == other.bytes {
                done += other.bytes
            }
        }
        let clamped: Int64 = min(max(received, 0), file.bytes)
        return min(1, Double(done + clamped) / total)
    }

    private func finish(file: SenseModel.File, generation gen: Int,
                        outcome: RangeDownloadDelegate.Outcome, error: Error?) {
        guard gen == generation else { return }
        watchdog?.cancel(); watchdog = nil
        session?.finishTasksAndInvalidate()
        session = nil
        task = nil
        delegate = nil
        switch outcome {
        case .alreadyComplete:
            verifyPart(file: file, generation: gen)
        case .restartFresh:
            // The server rejected our resume offset (416, or a
            // Content-Range that does not start where the partial
            // ends). The partial cannot be trusted as a prefix;
            // drop it and retry this file once from byte zero.
            try? FileManager.default.removeItem(at: SenseModel.partPath(file))
            if freshRetried {
                pauseOrFail("The download server wouldn't resume \(file.name). Try again on Wi-Fi.")
            } else {
                freshRetried = true
                start(file: file, generation: gen)
            }
        case .httpError(let code):
            pauseOrFail("Download failed (HTTP \(code)). Your progress is kept; resume on Wi-Fi.")
        case .oversize:
            failDeletingAll("The downloaded \(file.name) was larger than expected. It was deleted; try again on Wi-Fi.")
        case .writeFailed(let message):
            pauseOrFail("Couldn't save the download: \(message) Your progress is kept.")
        case .receiving:
            if let error {
                let nsError = error as NSError
                if nsError.code == NSURLErrorCancelled {
                    // Not the owner's pause (that bumps the generation
                    // and never reaches here); the system stopped it.
                    pauseOrFail("The download was interrupted. Your progress is kept; resume on Wi-Fi.")
                } else {
                    pauseOrFail("Download failed: \(error.localizedDescription) Your progress is kept; resume on Wi-Fi.")
                }
                return
            }
            let partSize = SenseModel.sizeOnDisk(SenseModel.partPath(file))
            if partSize == file.bytes {
                verifyPart(file: file, generation: gen)
            } else if partSize >= 0 && partSize < file.bytes {
                // Clean close with bytes missing: keep the partial,
                // the next resume asks for the rest.
                pauseOrFail("The connection ended early. Your progress is kept; resume on Wi-Fi.")
            } else {
                failDeletingAll("The downloaded \(file.name) didn't verify. It was deleted; try again on Wi-Fi.")
            }
        }
    }

    private func verifyPart(file: SenseModel.File, generation gen: Int) {
        state = .verifying
        verifyInFlight = true
        let part = SenseModel.partPath(file)
        // Verify off the main actor; the model file is about 240 MB.
        Task.detached(priority: .utility) {
            let ok = Self.verify(file: file, at: part)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.verifyInFlight = false
                guard gen == self.generation else {
                    // Deleted (or superseded) while verifying: settle
                    // on whatever is really on disk now.
                    if self.task == nil {
                        self.state = .missing
                        self.refresh()
                    }
                    return
                }
                if ok && self.pauseAfterVerify {
                    self.pauseAfterVerify = false
                    self.queue = []
                    self.current = nil
                    self.lastError = nil
                    self.state = .missing
                    self.refresh()
                } else if ok {
                    if !self.queue.isEmpty { self.queue.removeFirst() }
                    self.next(generation: gen)
                } else {
                    self.pauseAfterVerify = false
                    self.failDeletingAll(
                        "The downloaded \(file.name) didn't verify. It was deleted; try again on Wi-Fi.")
                }
            }
        }
    }

    /// Stop with progress kept: `.paused` when there is something to
    /// resume, `.failed` when nothing was ever downloaded.
    private func pauseOrFail(_ message: String) {
        queue = []
        current = nil
        lastError = message
        if let info = Self.resumableInfo() {
            state = .paused(fraction: info.fraction, file: info.file)
        } else {
            state = .failed(message)
        }
    }

    private func failDeletingAll(_ message: String) {
        queue = []
        current = nil
        lastError = message
        SenseModel.remove()
        state = .failed(message)
    }

    private struct ResumableInfo {
        let fraction: Double
        let file: String
        let downloaded: Int64
    }

    /// What a resume would build on, read fresh from disk: verified
    /// files plus each partial (clamped to its file's size). Nil when
    /// nothing usable is on disk.
    private static func resumableInfo() -> ResumableInfo? {
        var downloaded: Int64 = 0
        var firstIncomplete: String?
        for file in SenseModel.files {
            if SenseModel.sizeOnDisk(SenseModel.path(file)) == file.bytes {
                downloaded += file.bytes
            } else {
                if firstIncomplete == nil { firstIncomplete = file.name }
                let partSize = SenseModel.sizeOnDisk(SenseModel.partPath(file))
                downloaded += min(max(partSize, 0), file.bytes)
            }
        }
        guard downloaded > 0, let firstIncomplete else { return nil }
        let total = Double(SenseModel.totalBytes)
        let fraction = total > 0 ? min(1, Double(downloaded) / total) : 0
        return ResumableInfo(fraction: fraction, file: firstIncomplete,
                             downloaded: downloaded)
    }

    private nonisolated static func verify(file: SenseModel.File, at location: URL) -> Bool {
        let size = SenseModel.sizeOnDisk(location)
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

/// Streams one file's response body into its `.part` file, appending
/// when the server honours our Range request and restarting the file
/// when it does not. All mutable state is touched on the session's
/// serial delegate queue, except `invalidate()`, which the store calls
/// from the main actor when pausing/deleting; the lock keeps a late
/// data callback from writing into a file a resumed attempt has since
/// reopened.
private final class RangeDownloadDelegate: NSObject, URLSessionDataDelegate {
    enum Outcome {
        /// Body streamed (or is streaming) normally; judge by error
        /// and final on-disk size.
        case receiving
        /// Server said the requested range starts past the end and we
        /// already hold every byte: go straight to verification.
        case alreadyComplete
        /// Resume offset rejected (416 short of complete, or a
        /// Content-Range that does not continue our partial).
        case restartFresh
        case httpError(Int)
        /// More bytes arrived than the pinned file has.
        case oversize
        case writeFailed(String)
    }

    var onProgress: ((Int64) -> Void)?
    var onFinish: ((Outcome, Error?) -> Void)?

    private let file: SenseModel.File
    private let offset: Int64
    private let lock = NSLock()
    private var handle: FileHandle?
    private var invalidated = false
    private var outcome: Outcome = .receiving
    private var written: Int64
    private var lastReported: Int64

    init(file: SenseModel.File, offset: Int64, handle: FileHandle) {
        self.file = file
        self.offset = offset
        self.handle = handle
        self.written = offset
        self.lastReported = offset
    }

    /// Stop writing immediately (pause/delete). Bytes already written
    /// stay in the partial; anything still in flight is dropped, and
    /// the next resume re-asks for it by offset.
    func invalidate() {
        lock.withLock {
            invalidated = true
            try? handle?.close()
            handle = nil
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            lock.withLock { outcome = .httpError(-1) }
            completionHandler(.cancel)
            return
        }
        switch http.statusCode {
        case 200:
            // Full body. If we asked to resume, the server ignored the
            // Range header: truncate the partial and write this
            // response from byte zero instead of appending a second
            // copy of the file to it.
            var failed: String?
            lock.withLock {
                if offset > 0 {
                    do {
                        try handle?.truncate(atOffset: 0)
                        try handle?.seek(toOffset: 0)
                        written = 0
                        lastReported = 0
                    } catch {
                        failed = error.localizedDescription
                    }
                }
            }
            if let failed {
                lock.withLock { outcome = .writeFailed(failed) }
                completionHandler(.cancel)
            } else {
                completionHandler(.allow)
            }
        case 206:
            // Partial body: it must continue exactly where our partial
            // ends, and describe the same total size we pinned.
            let range = Self.parseContentRange(
                http.value(forHTTPHeaderField: "Content-Range"))
            let continuesPartial = range?.start == offset
            let sameTotal = range?.total == nil || range?.total == file.bytes
            if continuesPartial && sameTotal {
                completionHandler(.allow)
            } else {
                lock.withLock { outcome = .restartFresh }
                completionHandler(.cancel)
            }
        case 416:
            // Range not satisfiable: either we already hold the whole
            // file, or the partial is not a prefix of it any more.
            lock.withLock {
                outcome = offset == file.bytes ? .alreadyComplete : .restartFresh
            }
            completionHandler(.cancel)
        default:
            lock.withLock { outcome = .httpError(http.statusCode) }
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive data: Data) {
        var report: Int64?
        var cancel = false
        lock.withLock {
            guard !invalidated, let handle else { return }
            if case .receiving = outcome {} else { return }
            do {
                try handle.write(contentsOf: data)
            } catch {
                outcome = .writeFailed(error.localizedDescription)
                cancel = true
                return
            }
            written += Int64(data.count)
            if written > file.bytes {
                outcome = .oversize
                cancel = true
                return
            }
            // About one progress update per MiB is plenty for a
            // settings progress bar and keeps the main actor free.
            if written - lastReported >= 262_144 {
                lastReported = written
                report = written
            }
        }
        if cancel { dataTask.cancel() }
        if let report { onProgress?(report) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        let finalOutcome: Outcome = lock.withLock {
            try? handle?.close()
            handle = nil
            return outcome
        }
        onFinish?(finalOutcome, error)
    }

    /// "bytes 100-199/1000" (total may be "*") -> (start, total?).
    private static func parseContentRange(
        _ header: String?) -> (start: Int64, total: Int64?)? {
        guard let header else { return nil }
        let halves = header.split(separator: "/", maxSplits: 1)
        guard halves.count == 2 else { return nil }
        let rangePart = halves[0].trimmingCharacters(in: .whitespaces)
        guard rangePart.hasPrefix("bytes ") else { return nil }
        let bounds = rangePart.dropFirst(6).split(separator: "-", maxSplits: 1)
        guard bounds.count == 2 else { return nil }
        let startText = bounds[0].trimmingCharacters(in: .whitespaces)
        guard let start = Int64(startText) else { return nil }
        let totalText = halves[1].trimmingCharacters(in: .whitespaces)
        let total: Int64? = totalText == "*" ? nil : Int64(totalText)
        if totalText != "*" && total == nil { return nil }
        return (start: start, total: total)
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
///
/// The VAD is tuned for noisy rooms without a second model: 20 ms
/// frames, an adaptive noise floor (rolling 20th percentile + slow-up /
/// fast-down EMA, frozen while a segment is open), separate onset and
/// offset thresholds (hysteresis), onset confirmation over a few
/// frames, a 300 ms pre-roll so word onsets are not clipped, and a
/// hangover that merges short pauses instead of splitting sentences.
/// All knobs live in `VAD` below.
final class SenseEars: EarsBox, @unchecked Sendable {
    private(set) var mayRetry = true
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "flight.sensevoice", qos: .userInitiated)
    private var recognizer: SherpaOnnxOfflineRecognizer?
    private var buffer = [RouterEars.Words]()
    private var waiting: CheckedContinuation<RouterEars.Words?, Error>?
    private var closed = false

    /// Every VAD knob in one place. Sample counts are at 16 kHz, so
    /// 16 samples = 1 ms. RMS values are on the lifted microphone
    /// signal (see `send`), where quiet speech sits well above 0.02.
    private enum VAD {
        /// Analysis frame: 20 ms. Short enough to place onsets and
        /// pauses accurately, long enough for a stable RMS.
        static let frameSamples: Int = 320
        /// Audio kept before the onset trigger and prepended to the
        /// segment, so a soft first consonant is not clipped: 300 ms.
        static let preRollSamples: Int = 4_800
        /// Consecutive frames above the onset threshold before a
        /// segment opens: 3 x 20 ms = 60 ms. Rejects clicks and
        /// door slams; the pre-roll means real speech loses nothing.
        static let onsetConfirmFrames: Int = 3
        /// Onset threshold = max(minOnsetRMS, noiseFloor * onsetRatio).
        /// Speech must clear the room by about 3x to open a segment.
        static let minOnsetRMS: Float = 0.015
        static let onsetRatio: Float = 3.0
        /// Offset threshold = max(minOffsetRMS, noiseFloor *
        /// offsetRatio), additionally capped below the onset
        /// threshold. Lower than onset (hysteresis) so soft speech
        /// tails and intra-word dips do not close the segment.
        static let minOffsetRMS: Float = 0.010
        static let offsetRatio: Float = 1.8
        static let offsetCapOfOnset: Float = 0.75
        /// Noise-floor estimation, updated only while no segment is
        /// open (frozen during speech so speech cannot raise its own
        /// threshold): 20th percentile of the last 3 s of frame RMS,
        /// combined with an EMA that falls fast when the room quiets
        /// and rises slowly when it gets louder.
        static let noiseHistoryFrames: Int = 150
        /// The percentile is only trusted once this many frames
        /// (1 s) have been seen; before that it would just echo the
        /// first frames back as "noise" and could swallow an opening
        /// sentence spoken right after the call starts.
        static let noiseHistoryMinFrames: Int = 50
        static let noisePercentile: Float = 0.20
        static let noiseEMADown: Float = 0.10
        static let noiseEMAUp: Float = 0.015
        static let minNoiseFloor: Float = 0.001
        /// Cap so a very loud room cannot push the onset threshold
        /// past ordinary speech (onset then tops out at 0.12 RMS).
        static let maxNoiseFloor: Float = 0.04
        static let initialNoiseFloor: Float = 0.004
        /// Pauses shorter than this never split a segment: 400 ms.
        /// The hangover below is longer, so this is the guaranteed
        /// floor of the merge window, kept separate for tuning.
        static let pauseMergeSamples: Int = 6_400
        /// Trailing quiet that ends a sentence: 750 ms. Also the
        /// effective pause-merge window (max of the two values).
        static let hangoverSamples: Int = 12_000
        /// Quiet kept after the last voiced frame in the audio sent
        /// to the model: 200 ms of tail so final consonants survive;
        /// the rest of the hangover silence is trimmed before decode.
        static let tailPadSamples: Int = 3_200
        /// A segment needs at least this much voiced audio (100 ms,
        /// short enough for a one-syllable command) and this much
        /// total audio (250 ms) to be decoded at all; shorter bursts
        /// are treated as noise and dropped.
        static let minVoicedSamples: Int = 1_600
        static let minSegmentSamples: Int = 4_000
        /// Re-decode the growing segment about every 0.9 s for partials.
        static let partialEverySamples: Int = 14_400
        /// Partial decodes wait for at least 0.5 s of segment.
        static let minPartialSamples: Int = 8_000
        /// Force-finish very long speech so one segment can't grow
        /// forever: 20 s.
        static let segmentLimitSamples: Int = 16_000 * 20
    }

    // VAD state, touched only on `queue`.
    private var carry: [Float] = []
    private var segment: [Float] = []
    private var preRoll: [Float] = []
    private var speaking = false
    private var onsetFrames = 0
    private var quietSamples = 0
    private var voicedSamples = 0
    private var lastVoicedEnd = 0
    private var noiseFloor: Float = VAD.initialNoiseFloor
    private var noiseEMA: Float = VAD.initialNoiseFloor
    private var noiseHistory: [Float] = []
    private var sincePartial = 0
    private var lastPartial = ""

    private static let sampleRate = 16_000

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
        carry.append(contentsOf: samples)
        while carry.count >= VAD.frameSamples {
            let frame = Array(carry.prefix(VAD.frameSamples))
            carry.removeFirst(VAD.frameSamples)
            process(frame: frame)
        }
    }

    private var onsetThreshold: Float {
        max(VAD.minOnsetRMS, noiseFloor * VAD.onsetRatio)
    }

    private var offsetThreshold: Float {
        let byFloor = max(VAD.minOffsetRMS, noiseFloor * VAD.offsetRatio)
        return min(byFloor, onsetThreshold * VAD.offsetCapOfOnset)
    }

    private func process(frame: [Float]) {
        var sum: Float = 0
        for sample in frame { sum += sample * sample }
        let rms: Float = sqrt(sum / Float(frame.count))
        if speaking {
            processSpeaking(frame: frame, rms: rms)
        } else {
            processQuiet(frame: frame, rms: rms)
        }
    }

    /// No segment open: track the room, keep the pre-roll, and watch
    /// for a confirmed onset.
    private func processQuiet(frame: [Float], rms: Float) {
        updateNoiseFloor(rms: rms)
        preRoll.append(contentsOf: frame)
        if preRoll.count > VAD.preRollSamples {
            preRoll.removeFirst(preRoll.count - VAD.preRollSamples)
        }
        guard rms > onsetThreshold else {
            onsetFrames = 0
            return
        }
        onsetFrames += 1
        guard onsetFrames >= VAD.onsetConfirmFrames else { return }
        // Open the segment with the pre-roll, which already contains
        // the confirmation frames and the ~240 ms before them.
        speaking = true
        segment = preRoll
        preRoll = []
        onsetFrames = 0
        quietSamples = 0
        sincePartial = 0
        lastPartial = ""
        voicedSamples = VAD.onsetConfirmFrames * VAD.frameSamples
        lastVoicedEnd = segment.count
    }

    /// Segment open: the noise floor stays frozen at the value the
    /// segment opened with, so speech cannot raise its own threshold.
    private func processSpeaking(frame: [Float], rms: Float) {
        segment.append(contentsOf: frame)
        sincePartial += frame.count
        if rms > offsetThreshold {
            quietSamples = 0
            voicedSamples += frame.count
            lastVoicedEnd = segment.count
        } else {
            quietSamples += frame.count
        }
        let hangover = max(VAD.hangoverSamples, VAD.pauseMergeSamples)
        if quietSamples >= hangover || segment.count >= VAD.segmentLimitSamples {
            finishSegment()
        } else if sincePartial >= VAD.partialEverySamples {
            sincePartial = 0
            decodePartial()
        }
    }

    /// Rolling-percentile + EMA noise floor. Called only while no
    /// segment is open; candidate onset frames are included, which the
    /// low percentile and the slow EMA rise shrug off, and which lets
    /// the floor climb toward a genuinely loud room between segments.
    private func updateNoiseFloor(rms: Float) {
        noiseHistory.append(rms)
        if noiseHistory.count > VAD.noiseHistoryFrames {
            noiseHistory.removeFirst(noiseHistory.count - VAD.noiseHistoryFrames)
        }
        var percentileFloor: Float = VAD.initialNoiseFloor
        if noiseHistory.count >= VAD.noiseHistoryMinFrames {
            let sorted = noiseHistory.sorted()
            let index = Int(VAD.noisePercentile * Float(sorted.count - 1))
            percentileFloor = sorted[index]
        }
        let alpha: Float = rms < noiseEMA ? VAD.noiseEMADown : VAD.noiseEMAUp
        noiseEMA += alpha * (rms - noiseEMA)
        let combined: Float = max(percentileFloor, noiseEMA)
        noiseFloor = min(max(combined, VAD.minNoiseFloor), VAD.maxNoiseFloor)
    }

    private func decodePartial() {
        guard segment.count > VAD.minPartialSamples else { return }
        guard voicedSamples >= VAD.minVoicedSamples else { return }
        // Already on `queue`; decode inline so segments stay ordered.
        let text = decode(segment)
        guard !text.isEmpty, text != lastPartial else { return }
        lastPartial = text
        emit(RouterEars.Words(text: text, final: false, finished: 0.6))
    }

    private func finishSegment() {
        // Trim hangover silence past a short tail pad; internal
        // pauses (merged short stops) stay in the audio.
        let keep = min(segment.count, lastVoicedEnd + VAD.tailPadSamples)
        let samples = Array(segment.prefix(keep))
        let voiced = voicedSamples
        segment = []
        speaking = false
        quietSamples = 0
        voicedSamples = 0
        lastVoicedEnd = 0
        sincePartial = 0
        lastPartial = ""
        guard voiced >= VAD.minVoicedSamples else { return }
        guard samples.count >= VAD.minSegmentSamples else { return }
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
            self?.carry = []
            self?.segment = []
            self?.preRoll = []
            self?.speaking = false
            self?.onsetFrames = 0
        }
    }
}
