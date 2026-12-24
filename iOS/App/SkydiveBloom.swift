// Adapted from JuanQuenga/skydive-ios (Apache License 2.0,
// Copyright 2026 Raynan Wuyep and cell-use contributors).
// Modified for SkyDive: legacy UI adoption, mic level wired into strength.

import MetalKit
import SwiftUI

struct SkydiveBloom: View {
    let size: CGFloat
    let listening: Bool
    let visible: Bool
    /// Log-normalized microphone level, 0...1 (FlightLive.level).
    var level: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var fallback = false

    var body: some View {
        Group {
            if fallback {
                SkydiveEmblem(size:size)
            } else {
                GlassView(animated:visible && phase == .active && !reduceMotion,
                          listening:listening, level:level, fallback:$fallback)
                    .frame(width:size*1.13,height:size*1.13)
            }
        }
        .shadow(color:Color(red:0.09,green:0.29,blue:0.68).opacity(0.18),radius:15,y:12)
        .frame(width:size,height:size*1.2)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct GlassView: UIViewRepresentable {
    let animated: Bool
    let listening: Bool
    let level: Double
    @Binding var fallback: Bool

    func makeCoordinator() -> Driver { Driver() }

    func makeUIView(context:Context) -> MTKView {
        let view = MTKView(frame:.zero,device:MTLCreateSystemDefaultDevice())
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColorMake(0,0,0,0)
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.preferredFramesPerSecond = 30
        view.isPaused = true
        guard let device = view.device, let image = UIImage(named:"SkydiveHero")?.cgImage else {
            Task { @MainActor in fallback = true }
            return view
        }
        view.sampleCount = device.supportsTextureSampleCount(4) ? 4 : 1
        let driver = context.coordinator
        view.delegate = driver
        driver.setup = Task {
            do {
                let glass = try await SkydiveGlass.load(device:device,image:image,samples:view.sampleCount)
                guard !Task.isCancelled else { return }
                driver.glass = glass
                view.isPaused = !driver.animated
                view.draw()
            } catch {
                if !Task.isCancelled { fallback = true }
            }
        }
        return view
    }

    func updateUIView(_ view:MTKView,context:Context) {
        let driver = context.coordinator
        driver.animated = animated
        driver.listening = listening
        driver.level = level
        view.isPaused = !animated || driver.glass == nil
        if view.isPaused && driver.glass != nil { view.setNeedsDisplay() }
    }

    static func dismantleUIView(_ view:MTKView, coordinator:Driver) {
        view.isPaused = true
        view.delegate = nil
        coordinator.setup?.cancel()
        coordinator.glass = nil
    }

    @MainActor final class Driver: NSObject, MTKViewDelegate {
        var animated = false
        var listening = false
        var level: Double = 0
        var glass: SkydiveGlass?
        var setup: Task<Void,Never>?
        private var last: CFTimeInterval?
        private var time: Float = 0
        private var strength: Float = 0

        func mtkView(_ view:MTKView, drawableSizeWillChange size:CGSize) {
            if view.isPaused && glass != nil { view.draw() }
        }

        func draw(in view:MTKView) {
            guard let glass, let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable, let buffer = glass.queue.makeCommandBuffer(),
                  let encoder = buffer.makeRenderCommandEncoder(descriptor:pass) else { return }
            let now = CACurrentMediaTime()
            let dt = Float(min(0.05,now-(last ?? now)))
            last = now
            if animated {
                // VoiceLight shapes the log-normalized peak the same way the
                // old orb did; listening keeps a floor so the glass stays
                // awake between words, speech pushes it past that.
                let raw = min(1,max(0,level))
                let voice = Float(VoiceLight.shape(raw*raw*0.82,0.028))
                let target = listening ? max(0.35,voice) : voice*0.4
                let rate: Float = target > strength ? 14 : 5
                strength += (target-strength)*min(1,dt*rate)
                time += dt*(1+strength*0.32)
            }
            glass.draw(encoder,time:time,listening:strength)
            buffer.present(drawable)
            buffer.commit()
        }
    }
}
