import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// A closer look and on-device text anchors, both free and local.
///
/// Zoom: the model asks for one rectangle of the newest picture (the `zoom`
/// tool in PhoneMove) and gets that part back enlarged on the next turn, so
/// small text and crowded controls can be read before tapping, instead of
/// guessing. The crop is taken from the full-resolution frame, not from the
/// downscaled picture the model saw, so it carries real extra detail.
///
/// OCR anchors: Vision's text recognition runs on this phone (zh-Hans and
/// English), and the words it finds, with their centers, can be listed next
/// to the picture. That gives the model exact coordinates for text it can
/// already see, at no provider cost. It is on unless turned off
/// (`flight.ocrAnchors` = false), like the coordinate marks: it costs no
/// money, only a bounded slice of time and some prompt text. The screen
/// picture already goes to the provider, so anchors expose nothing new —
/// but they must never be written into history, where screen text would
/// outlive the turn (see the integration notes).
///
/// Integration (the executors live in RouterCall and GeminiLive, which this
/// file deliberately does not touch). Adding `PhoneMove.zoom` makes both
/// `carryOut` switches fail to compile until a case is added; that is on
/// purpose, so the tool is never advertised without an executor.
///
/// RouterCall (OpenAI-compatible path):
///   1. Keep `private var pendingZoom: VisionTools.ZoomResult?` and a
///      per-request counter, reset in `serve` and after any gesture, and
///      refuse past 3 zooms in one request ("Look at the full screen and
///      act, or reply.") so a model cannot zoom in a loop, paying a turn
///      and an image each time.
///   2. In `carryOut`, add:
///        case .zoom(let rect):
///            guard let frame = shown?.image ?? capture?.latestFrame,
///                  let zoom = await Task.detached(priority: .userInitiated,
///                      operation: { VisionTools.zoomJPEG(frame, rect: rect) }).value
///            else { return outcome(false, "There is no picture to zoom into yet.") }
///            pendingZoom = zoom
///            return outcome(true, VisionTools.zoomNote(zoom,
///                scale: hands.pixels ? shown?.size ?? (1000, 1000) : (1000, 1000)))
///      `moved` and `over` stay untouched, so the serve loop goes round
///      once more and the model sees the crop before acting.
///   3. In `picture(after:)`, if `pendingZoom` is set, clear it and return
///      `VisionTools.openAIMessage(zoom, scale: ...)` instead of the full
///      screen for that one turn. Do not update `shown`: taps are still
///      checked against the full frame by `outdated`, and the turn after
///      shows the full screen again. Like every picture, the crop is sent
///      only in that turn's request and never kept in `history`; the tool
///      result note in history records which rectangle it covered and how
///      to convert crop coordinates back to full-picture ones.
///   4. OCR: in `picture(after:)`, start
///      `let ocr = Task { await VisionTools.anchors(in: image) }` next to
///      the photo work and append
///      `VisionTools.anchorPrompt(await ocr.value, scale: ...)` to the
///      text part when it is not empty. `anchors` bounds its own wait
///      (0.4 s by default) and returns [] when off, slow or failed, so the
///      control path is never held up for long; the same scale rule as
///      zoom applies (`hands.pixels ? shown size : (1000, 1000)`).
///      Anchors belong to the exact frame they were read from: never cache
///      them across screens, and never append them to `history`.
///
/// GeminiLive (realtime path): tool results there are text only, and
/// pictures go through `realtimeInput`, so in its `carryOut` add:
///        case .zoom(let rect):
///            guard let frame = capture?.latestFrame,
///                  let zoom = VisionTools.zoomJPEG(frame, rect: rect)
///            else { return "failed. There is no picture to zoom into yet." }
///            sendQuietly(["realtimeInput": ["video": VisionTools.geminiBlob(zoom)]])
///            lastFrameSent = now + 2   // hold the crop ~3 s before the
///                                      // once-a-second full frame resumes
///            return "ok. " + VisionTools.zoomNote(zoom)
/// Gemini counts 0-1000, so the default scale is right. OCR anchors have
/// no natural slot in the realtime stream; leave them to RouterCall
/// unless a text input is added for them.
enum VisionTools {
    /// On unless the owner turns it off; costs nothing but a little time
    /// and prompt text. A Settings toggle can bind to this key later,
    /// the way MarkChoice's does.
    static let anchorsKey = "flight.ocrAnchors.v2"
    static var anchorsEnabled: Bool {
        UserDefaults.standard.object(forKey: anchorsKey) as? Bool ?? false
    }

    // MARK: Zoom

    /// One enlarged crop, ready to send. `rect` is the part of the full
    /// picture it actually covers, normalized 0-1 from the top left; it
    /// can be larger than what was asked for (tiny requests are widened
    /// for context), which is why the note quotes this rect, not the ask.
    struct ZoomResult {
        let data: Data
        let width: Int
        let height: Int
        let rect: CGRect
    }

    /// Crop `rect` (normalized 0-1, top-left origin) out of the
    /// full-resolution `image` and enlarge it: up to 4x, never past
    /// `maxSide` on the long side, so a small crop gets legible without
    /// paying for a huge picture. JPEG at higher quality than the full
    /// screen, because reading small text is the whole point. Blocking
    /// CPU work like ScreenPatch.photo; call it off the main actor.
    static func zoomJPEG(_ image: CGImage, rect asked: CGRect,
                         maxSide: Int = 1024, quality: Double = 0.85) -> ZoomResult? {
        guard image.width > 0, image.height > 0 else { return nil }
        guard asked.width > 0, asked.height > 0 else { return nil }
        let rect = expanded(asked)
        let frameW = Double(image.width)
        let frameH = Double(image.height)
        var box = CGRect(x: rect.minX * frameW, y: rect.minY * frameH,
                         width: rect.width * frameW, height: rect.height * frameH)
        box = box.integral
        box = box.intersection(CGRect(x: 0, y: 0, width: frameW, height: frameH))
        guard box.width >= 8, box.height >= 8 else { return nil }
        guard let crop = image.cropping(to: box) else { return nil }
        let actual = CGRect(x: box.minX / frameW, y: box.minY / frameH,
                            width: box.width / frameW, height: box.height / frameH)
        let cropLong = Double(max(crop.width, crop.height))
        let cap = Double(max(64, maxSide))
        var scale = cap / cropLong
        if scale > 4 { scale = 4 }
        let outW = max(1, Int((Double(crop.width) * scale).rounded()))
        let outH = max(1, Int((Double(crop.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(data: nil, width: outW, height: outH,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(crop, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        guard let enlarged = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(target, enlarged, options)
        guard CGImageDestinationFinalize(target) else { return nil }
        return ZoomResult(data: data as Data, width: outW, height: outH, rect: actual)
    }

    /// Clamp to the picture and widen very small requests, centered, so
    /// the crop keeps some context around the thing being read.
    private static func expanded(_ asked: CGRect) -> CGRect {
        let x0 = min(max(asked.minX, 0), 1)
        let y0 = min(max(asked.minY, 0), 1)
        let x1 = min(max(asked.maxX, 0), 1)
        let y1 = min(max(asked.maxY, 0), 1)
        var rect = CGRect(x: x0, y: y0, width: max(x1 - x0, 0.01), height: max(y1 - y0, 0.01))
        let minW = 0.08
        let minH = 0.05
        if rect.width < minW {
            let center = rect.midX
            rect.origin.x = min(max(center - minW / 2, 0), 1 - minW)
            rect.size.width = minW
        }
        if rect.height < minH {
            let center = rect.midY
            rect.origin.y = min(max(center - minH / 2, 0), 1 - minH)
            rect.size.height = minH
        }
        return rect
    }

    /// What the model is told about the crop: where it sits in the full
    /// picture, and how to turn a place in the crop back into a tap on
    /// the full picture. `scale` is what the model counts in, the same
    /// (1000, 1000) or picture pixels the rest of the tools use; places
    /// inside the crop are always counted 0-1000 across and down it.
    static func zoomNote(_ zoom: ZoomResult, scale: (Double, Double) = (1000, 1000)) -> String {
        let x0 = Int((zoom.rect.minX * scale.0).rounded())
        let y0 = Int((zoom.rect.minY * scale.1).rounded())
        let x1 = Int((zoom.rect.maxX * scale.0).rounded())
        let y1 = Int((zoom.rect.maxY * scale.1).rounded())
        let unit = scale.0 == 1000 && scale.1 == 1000
            ? "of the full picture (0-1000)" : "in pixels of the full picture"
        return "A zoomed crop of that part follows next. It covers x \(x0) to \(x1), "
            + "y \(y0) to \(y1) \(unit). Nothing was tapped. Read it, then act on the "
            + "full picture: a place counted (cx, cy) 0-1000 across and down the crop "
            + "is x = \(x0) + cx/1000 * \(x1 - x0), y = \(y0) + cy/1000 * \(y1 - y0) "
            + "on the full picture. Tap that converted place, never the crop numbers."
    }

    /// The crop as one OpenAI-compatible user message, the same shape
    /// RouterCall's `picture` builds for the full screen.
    static func openAIMessage(_ zoom: ZoomResult,
                              scale: (Double, Double) = (1000, 1000)) -> [String: Any] {
        let text: [String: Any] = ["type": "text", "text": zoomNote(zoom, scale: scale)]
        let image: [String: Any] = ["type": "image_url",
                                    "image_url": ["url": "data:image/jpeg;base64,"
                                                  + zoom.data.base64EncodedString()]]
        return ["role": "user", "content": [text, image] as [[String: Any]]]
    }

    /// The crop as a Gemini Live realtime video blob, the same shape
    /// GeminiLive's `sendFrame` sends for the full screen.
    static func geminiBlob(_ zoom: ZoomResult) -> [String: Any] {
        ["data": zoom.data.base64EncodedString(), "mimeType": "image/jpeg"]
    }

    // MARK: OCR anchors

    /// One piece of text found on the screen. `rect` is normalized 0-1
    /// from the top left, the way the model counts, not Vision's
    /// bottom-left origin.
    struct Anchor: Equatable {
        let text: String
        let rect: CGRect
        let confidence: Float
        var center: CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
    }

    /// Anchors for one frame, without holding up the caller: recognition
    /// runs detached, and if it has not finished within `timeout`
    /// seconds the answer is [] and the late result is dropped. Also []
    /// when the owner turned anchors off (unless `force`), when Vision
    /// cannot read the frame, or when it finds nothing. The first call
    /// in a process can be the slowest while Vision warms up; that only
    /// means the first picture goes without anchors.
    static func anchors(in image: CGImage, timeout: Double = 0.4,
                        force: Bool = false) async -> [Anchor] {
        guard force || anchorsEnabled else { return [] }
        // A continuation race, not a task group: a group would still wait
        // for the recognition child after the timeout, and awaiting a
        // detached task does not answer cancellation. Here the timeout
        // really returns; the recognition finishes in the background and
        // its result is dropped by the gate.
        return await withCheckedContinuation { continuation in
            let gate = OnceGate()
            Task.detached(priority: .userInitiated) {
                let found = VisionTools.recognize(image)
                if gate.claim() { continuation.resume(returning: found) }
            }
            Task.detached(priority: .userInitiated) {
                try? await Task.sleep(for: .seconds(max(0.05, timeout)))
                if gate.claim() { continuation.resume(returning: []) }
            }
        }
    }

    /// Lets exactly one of the two racers above answer.
    private final class OnceGate: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if claimed { return false }
            claimed = true
            return true
        }
    }

    /// The recognition itself. Blocking; call it off the main actor and
    /// off the control path (through `anchors`, normally). Defensive by
    /// design: languages are filtered to what this system actually
    /// supports (the zh-Hans assets may not be present), and any Vision
    /// failure is [] rather than an error the call has to handle.
    static func recognize(_ image: CGImage) -> [Anchor] {
        let small = scaled(image, maxWidth: 900) ?? image
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // The default ignores text under about 1/32 of the height, which
        // is most small labels; 1/100 keeps them without much noise.
        request.minimumTextHeight = 0.01
        let wanted = ["zh-Hans", "en-US"]
        if let supported = try? request.supportedRecognitionLanguages() {
            let usable = wanted.filter { supported.contains($0) }
            // If neither is supported, leave Vision's default languages
            // rather than asking for something it will refuse.
            if !usable.isEmpty { request.recognitionLanguages = usable }
        } else {
            request.recognitionLanguages = wanted
        }
        let handler = VNImageRequestHandler(cgImage: small, options: [:])
        do { try handler.perform([request]) } catch { return [] }
        guard let found = request.results else { return [] }
        var anchors: [Anchor] = []
        for observation in found {
            guard let best = observation.topCandidates(1).first else { continue }
            let text = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 80, best.confidence >= 0.3 else { continue }
            let box = observation.boundingBox
            let rect = CGRect(x: box.minX, y: 1 - box.maxY,
                              width: box.width, height: box.height)
            anchors.append(Anchor(text: text, rect: rect, confidence: best.confidence))
        }
        return cleaned(anchors)
    }

    /// Reading order (rows top to bottom, then left to right), near
    /// duplicates dropped, and a cap so a dense screen cannot flood the
    /// prompt.
    private static func cleaned(_ anchors: [Anchor]) -> [Anchor] {
        let sorted = anchors.sorted { a, b in
            let rowA = (a.rect.minY / 0.02).rounded()
            let rowB = (b.rect.minY / 0.02).rounded()
            if rowA != rowB { return rowA < rowB }
            return a.rect.minX < b.rect.minX
        }
        var kept: [Anchor] = []
        for anchor in sorted {
            let duplicate = kept.contains { other in
                other.text == anchor.text
                    && abs(other.rect.midX - anchor.rect.midX) < 0.02
                    && abs(other.rect.midY - anchor.rect.midY) < 0.02
            }
            if !duplicate { kept.append(anchor) }
            if kept.count >= 64 { break }
        }
        return kept
    }

    /// The anchor list as prompt text, to sit next to the picture it was
    /// read from. Centers are quoted in whatever the model counts in
    /// (`scale`), and the whole block is capped in lines and characters
    /// so its token cost stays bounded and predictable.
    static func anchorPrompt(_ anchors: [Anchor], scale: (Double, Double) = (1000, 1000),
                             limit: Int = 48) -> String {
        guard !anchors.isEmpty else { return "" }
        let unit = scale.0 == 1000 && scale.1 == 1000
            ? "0-1000 across and down the picture" : "pixels of the picture"
        let head = "On-device OCR text anchors (\"text\" @ center x,y, \(unit)). "
            + "OCR can miss or misread, so trust the picture if they disagree, "
            + "and use zoom to check small text:"
        var lines = [head]
        var chars = head.count
        for anchor in anchors.prefix(max(1, limit)) {
            let x = Int((anchor.rect.midX * scale.0).rounded())
            let y = Int((anchor.rect.midY * scale.1).rounded())
            var clean = anchor.text.replacingOccurrences(of: "\"", with: "'")
            clean = clean.replacingOccurrences(of: "\n", with: " ")
            let line = "- \"\(clean)\" @ (\(x),\(y))"
            if chars + line.count > 2000 { break }
            lines.append(line)
            chars += line.count + 1
        }
        return lines.count > 1 ? lines.joined(separator: "\n") : ""
    }

    /// A narrower copy for recognition: full frames are slower to read
    /// and no more accurate once text is a few dozen pixels tall.
    /// Normalized coordinates make the scale invisible to callers.
    private static func scaled(_ image: CGImage, maxWidth: Int) -> CGImage? {
        guard image.width > maxWidth else { return image }
        let ratio = Double(maxWidth) / Double(image.width)
        let width = maxWidth
        let height = max(1, Int((Double(image.height) * ratio).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
