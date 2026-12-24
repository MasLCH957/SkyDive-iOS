import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import Photos

/// Whether a sharing session is also recorded to Photos. Off unless the
/// owner turns it on; iOS allows only one system recording at a time, so
/// SkyDive records the frames it already receives instead.
enum RecordChoice {
    static let key = "flight.recordWhileSharing"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }
}

/// Writes the shared screen (the upright frames Capture already renders)
/// plus microphone PCM to an H.264/AAC mp4, then saves it to Photos.
/// Everything runs on one serial queue off the capture queues; any failure
/// drops recording silently and never touches the control channel.
final class SessionRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dive.recording", qos: .utility)
    private var writer: AVAssetWriter?
    private var videoIn: AVAssetWriterInput?
    private var audioIn: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var file: URL?
    private var size = CGSize.zero
    private var startedAt = 0.0
    private var lastVideo = -1.0
    private var lastAudioEnd = -1.0
    private var frames = 0
    private var capped = false
    private var done = false
    private var lastSizeCheck = 0.0

    private static let maxSeconds = 30.0 * 60
    private static let maxBytes: Int64 = 500 * 1024 * 1024
    private static let sampleRate = 48_000.0

    /// A rendered screen frame, stamped with system uptime like Capture.
    func frame(_ image: CGImage, at when: Double) {
        queue.async { [self] in append(image, at: when) }
    }

    /// Mono Int16 PCM at 48 kHz, as CaptureAudio sends it on.
    func audio(_ data: Data, at when: Double) {
        queue.async { [self] in append(data, at: when) }
    }

    private func time(_ uptime: Double) -> CMTime {
        CMTime(value: Int64((uptime * 600).rounded()), timescale: 600)
    }

    private func begin(_ image: CGImage, at when: Double) -> Bool {
        let width = max(2, image.width - image.width % 2)
        let height = max(2, image.height - image.height % 2)
        size = CGSize(width: width, height: height)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("skydive-\(UUID().uuidString).mp4")
        guard let out = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return false }
        let bitrate = min(8_000_000, max(1_000_000, width * height * 4))
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoMaxKeyFrameIntervalKey: 48,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
        ])
        audio.expectsMediaDataInRealTime = true
        guard out.canAdd(video), out.canAdd(audio) else { return false }
        out.add(video)
        out.add(audio)
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard out.startWriting() else { return false }
        out.startSession(atSourceTime: time(when))
        writer = out
        videoIn = video
        audioIn = audio
        file = url
        startedAt = when
        lastSizeCheck = when
        return true
    }

    private func append(_ image: CGImage, at when: Double) {
        guard !done, !capped else { return }
        if writer == nil {
            guard begin(image, at: when) else { done = true; return }
        }
        guard let writer, writer.status == .writing, let videoIn, let adaptor,
              videoIn.isReadyForMoreMediaData, when > lastVideo else { return }
        if when - startedAt > Self.maxSeconds { capped = true; return }
        if when - lastSizeCheck > 5 {
            lastSizeCheck = when
            if let file, let bytes = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber,
               bytes.int64Value > Self.maxBytes {
                capped = true
                return
            }
        }
        guard let pool = adaptor.pixelBufferPool else { return }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let buffer else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: Int(size.width), height: Int(size.height),
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        // CGContext is bottom-up, the pixel buffer top-down: flip, then fit
        // the frame inside the recording size without stretching it.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        let scale = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let drawn = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: (size.width - drawn.width) / 2,
                                       y: (size.height - drawn.height) / 2,
                                       width: drawn.width, height: drawn.height))
        if adaptor.append(buffer, withPresentationTime: time(when)) {
            lastVideo = when
            frames += 1
        }
    }

    private func append(_ data: Data, at when: Double) {
        guard !done, !capped, let writer, writer.status == .writing, let audioIn,
              audioIn.isReadyForMoreMediaData else { return }
        let samples = data.count / 2
        guard samples > 0 else { return }
        // The chunk arrives as it ends; stamp it by its start, never before
        // the previous chunk or the session start.
        var start = when - Double(samples) / Self.sampleRate
        start = max(start, startedAt, lastAudioEnd)
        var format: CMAudioFormatDescription?
        var asbd = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
            mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        guard CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &format) == noErr, let format else { return }
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: data.count,
            blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
            dataLength: data.count, flags: 0, blockBufferOut: &block) == noErr,
              let block else { return }
        let copied = data.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block,
                                          offsetIntoDestination: 0, dataLength: data.count)
        }
        guard copied == noErr else { return }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(Self.sampleRate)),
                                        presentationTimeStamp: time(start),
                                        decodeTimeStamp: .invalid)
        var entrySize = data.count
        guard CMSampleBufferCreate(
            allocator: nil, dataBuffer: block, dataReady: true,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: format,
            sampleCount: samples, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 1, sampleSizeArray: &entrySize,
            sampleBufferOut: &sample) == noErr, let sample else { return }
        if audioIn.append(sample) {
            lastAudioEnd = start + Double(samples) / Self.sampleRate
        }
    }

    /// Stop, save to Photos, and report one line for the owner. A recording
    /// with no frames reports nothing.
    func finish(_ report: @escaping @Sendable (String) -> Void) {
        queue.async { [self] in
            guard !done else { return }
            done = true
            guard let writer, let file, frames > 0 else {
                if let file { try? FileManager.default.removeItem(at: file) }
                return
            }
            videoIn?.markAsFinished()
            audioIn?.markAsFinished()
            let wasCapped = capped
            writer.finishWriting {
                guard writer.status == .completed else {
                    try? FileManager.default.removeItem(at: file)
                    report(L.t("The recording couldn’t be saved.", "录制无法保存。"))
                    return
                }
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    guard status == .authorized || status == .limited else {
                        try? FileManager.default.removeItem(at: file)
                        report(L.t("Recording not saved. Allow Photos access in Settings to keep recordings.", "录制未保存。在设置中允许照片访问，才能保留录制。"))
                        return
                    }
                    PHPhotoLibrary.shared().performChanges({
                        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
                    }) { saved, _ in
                        try? FileManager.default.removeItem(at: file)
                        if saved {
                            report(wasCapped
                                ? L.t("Recording saved to Photos (stopped at the size limit).", "录制已保存到照片（达到大小上限而停止）。")
                                : L.t("Recording saved to Photos.", "录制已保存到照片。"))
                        } else {
                            report(L.t("The recording couldn’t be saved to Photos.", "录制无法保存到照片。"))
                        }
                    }
                }
            }
        }
    }
}
