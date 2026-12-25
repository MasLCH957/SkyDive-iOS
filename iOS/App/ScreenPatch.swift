import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Small comparisons and the picture itself, all without the graphics chip,
/// which iOS takes away from an app that isn't in front.
enum ScreenPatch {
    /// How different one spot is, from 0 to 255.
    static func change(_ old: CGImage, _ new: CGImage, x: Double, y: Double) -> Double? {
        guard let a = patch(old, x, y), let b = patch(new, x, y) else { return nil }
        return zip(a, b).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count)
    }
    private static func patch(_ image: CGImage, _ x: Double, _ y: Double) -> [UInt8]? {
        let w = Double(image.width), h = Double(image.height), across = w * 0.14, down = h * 0.05
        let box = CGRect(x: min(max(0, x * w - across / 2), w - across), y: min(max(0, y * h - down / 2), h - down), width: across, height: down)
        guard let part = image.cropping(to: box.integral) else { return nil }
        var values = [UInt8](repeating: 0, count: 16 * 12)
        let drawn = values.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 16, height: 12, bitsPerComponent: 8, bytesPerRow: 16,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            context.interpolationQuality = .low
            context.draw(part, in: CGRect(x: 0, y: 0, width: 16, height: 12))
            return true
        }
        return drawn ? values : nil
    }

    /// The screen in 48 by 96 grays, without the status bar.
    static func outline(_ image: CGImage) -> [UInt8] {
        let top = image.height * 7 / 100
        guard let part = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: image.height - top)) else { return [] }
        var values = [UInt8](repeating: 0, count: 48 * 96)
        let drawn = values.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 48, height: 96, bitsPerComponent: 8, bytesPerRow: 48,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            context.interpolationQuality = .low
            context.draw(part, in: CGRect(x: 0, y: 0, width: 48, height: 96))
            return true
        }
        return drawn ? values : []
    }
    /// A blinking cursor is too small to count. A checkbox or a digit isn't.
    static func differs(_ old: [UInt8], _ new: [UInt8]) -> Bool {
        guard old.count == new.count else { return true }
        var cells = 0
        for (a, b) in zip(old, new) where abs(Int(a) - Int(b)) > 10 { cells += 1 }
        return cells >= 3
    }

    /// How many outline cells changed, for judging a big screen change.
    static func changedCells(_ old: [UInt8], _ new: [UInt8]) -> Int {
        guard old.count == new.count else { return new.count }
        return zip(old, new).filter { abs(Int($0.0) - Int($0.1)) > 10 }.count
    }

    /// The picture for the model. With `mark`, a faint coordinate grid
    /// (lines every 100 of 0-1000, labelled) and a red crosshair on the
    /// last tap are drawn on it — MiniSkydive's self-calibration marks
    /// (Apache-2.0). Only this copy is marked; recording and the owner's
    /// screen never see them.
    static func photo(_ image: CGImage, tall: Int = 1024, quality: Double = 0.75,
                      mark: Bool = false, lastTap: (x: Double, y: Double)? = nil) -> (data: Data, width: Int, height: Int)? {
        let ratio = min(1, Double(tall) / Double(max(image.width, image.height)))
        let width = Int(Double(image.width) * ratio), height = Int(Double(image.height) * ratio)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        if mark { drawMarks(context, width: width, height: height, lastTap: lastTap) }
        guard let small = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, small, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(target) ? (data as Data, width, height) : nil
    }

    private static func drawMarks(_ context: CGContext, width: Int, height: Int,
                                  lastTap: (x: Double, y: Double)?) {
        // CGContext is bottom-up; flip so 0 is the top, as the model counts.
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let w = CGFloat(width), h = CGFloat(height)
        context.setStrokeColor(CGColor(red: 1, green: 0.15, blue: 0.15, alpha: 0.32))
        context.setLineWidth(1)
        for step in stride(from: 100, through: 900, by: 100) {
            let x = w * CGFloat(step) / 1000, y = h * CGFloat(step) / 1000
            context.move(to: CGPoint(x: x, y: 0)); context.addLine(to: CGPoint(x: x, y: h))
            context.move(to: CGPoint(x: 0, y: y)); context.addLine(to: CGPoint(x: w, y: y))
        }
        context.strokePath()
        // Labels along the top and left edges, small enough not to hide text.
        context.setFillColor(CGColor(red: 1, green: 0.15, blue: 0.15, alpha: 0.85))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, max(9, w / 42), nil)
        func label(_ text: String, at point: CGPoint) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
                                           NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                                               CGColor(red: 1, green: 0.15, blue: 0.15, alpha: 0.9)]))
            context.saveGState()
            context.translateBy(x: point.x, y: point.y)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }
        for step in stride(from: 0, through: 900, by: 100) {
            label("\(step)", at: CGPoint(x: w * CGFloat(step) / 1000 + 2, y: max(11, w / 36)))
            if step > 0 { label("\(step)", at: CGPoint(x: 2, y: h * CGFloat(step) / 1000 - 2)) }
        }
        if let lastTap {
            let cx = w * CGFloat(lastTap.x) / 1000, cy = h * CGFloat(lastTap.y) / 1000
            let r = max(10, w / 28)
            context.setStrokeColor(CGColor(red: 1, green: 0.1, blue: 0.1, alpha: 0.95))
            context.setLineWidth(2.5)
            context.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            context.move(to: CGPoint(x: cx - r * 1.5, y: cy)); context.addLine(to: CGPoint(x: cx + r * 1.5, y: cy))
            context.move(to: CGPoint(x: cx, y: cy - r * 1.5)); context.addLine(to: CGPoint(x: cx, y: cy + r * 1.5))
            context.strokePath()
        }
        context.restoreGState()
    }
}
