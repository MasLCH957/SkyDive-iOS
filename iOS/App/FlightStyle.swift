import SwiftUI

/// Legacy (JuanQuenga/skydive-ios) palette: deep ink, one blue, pale sky.
enum FlightPalette {
    static let ink = Color(red: 0.09, green: 0.16, blue: 0.26)
    static let detail = Color(red: 0.09, green: 0.16, blue: 0.26).opacity(0.73)
    static let action = Color(red: 0.14, green: 0.35, blue: 0.88)
    static let sea = Color(red: 0.14, green: 0.35, blue: 0.88)
    static let sheet = Color(red: 0.98, green: 0.99, blue: 1)
    static let skyTop = Color(red: 0.88, green: 0.94, blue: 1)
    static let grouped = Color(red: 0.949, green: 0.949, blue: 0.969)
}

/// A quiet lower edge keeps the fixed call controls readable, even on a short screen.
struct FlightSky: View {
    /// Behind pages that are for reading.
    var calm = false
    var body: some View {
        LinearGradient(
            colors: calm ? [FlightPalette.grouped, FlightPalette.grouped]
                : [FlightPalette.skyTop, FlightPalette.sheet],
            startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct FlightButton: ButtonStyle {
    enum Tone { case primary, quiet, danger }
    let tone: Tone
    /// For the one button that starts a call.
    let large: Bool
    init(_ tone: Tone = .primary, large: Bool = false) {
        self.tone = tone
        self.large = large
    }
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        let quiet = tone == .quiet
        // Legacy capsule: three-stop blue gradient, white rim, blue shadow;
        // red gradient while a session is live (danger tone).
        let fill: [Color] = tone == .danger
            ? [Color(red: 0.85, green: 0.17, blue: 0.23), Color(red: 0.72, green: 0.08, blue: 0.17)]
            : [Color(red: 0.07, green: 0.42, blue: 0.92), FlightPalette.action, Color(red: 0.18, green: 0.23, blue: 0.78)]
        configuration.label
            .font(large ? .title3.weight(.semibold) : .headline).multilineTextAlignment(.center)
            .padding(.horizontal, 20).padding(.vertical, 15)
            .frame(maxWidth: .infinity, minHeight: 60)
            .foregroundStyle(quiet ? FlightPalette.ink : .white)
            .background {
                if quiet {
                    Capsule().fill(Color.white.opacity(0.85))
                } else {
                    Capsule().fill(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay(Capsule().strokeBorder(quiet ? FlightPalette.ink.opacity(0.08) : .white.opacity(0.24), lineWidth: 1))
            .shadow(color: quiet ? .clear : (tone == .danger ? Color.red : FlightPalette.action).opacity(0.20), radius: 14, y: 7)
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && !reduced ? 0.975 : 1)
            .opacity(!enabled ? 0.5 : configuration.isPressed ? 0.82 : 1)
            .animation(reduced ? nil : .smooth(duration: 0.17), value: configuration.isPressed)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// The smaller choice beside a main button.
struct FlightTextButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium)).foregroundStyle(FlightPalette.action)
            .padding(.horizontal, 6).frame(minHeight: 44).contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// Soft tip and an asymmetric, rounded notch. This same silhouette is used at
/// wordmark size and in the voice visualization.
struct FlightPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0.04, y: 0.33))
        p.addCurve(
            to: CGPoint(x: 0.34, y: 0.035), control1: CGPoint(x: -0.03, y: 0.1),
            control2: CGPoint(x: 0.104, y: -0.045))
        p.addLine(to: CGPoint(x: 0.845, y: 0.24))
        p.addCurve(
            to: CGPoint(x: 0.86, y: 0.62), control1: CGPoint(x: 1.045, y: 0.306),
            control2: CGPoint(x: 1.03, y: 0.563))
        p.addLine(to: CGPoint(x: 0.739, y: 0.653))
        p.addQuadCurve(to: CGPoint(x: 0.645, y: 0.752), control: CGPoint(x: 0.659, y: 0.674))
        p.addLine(to: CGPoint(x: 0.616, y: 0.857))
        p.addCurve(
            to: CGPoint(x: 0.232, y: 0.844), control1: CGPoint(x: 0.561, y: 1.045),
            control2: CGPoint(x: 0.303, y: 1.037))
        p.closeSubpath()
        return p.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width, y: rect.height))
    }
}

/// Six arcs with softened joins. Unlike a stroke around a moving path, the
/// inset light follows the silhouette at every size.
private struct CloudShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let turn = CGFloat.pi / 3
        func point(_ angle: CGFloat, _ r: CGFloat) -> CGPoint {
            CGPoint(
                x: rect.midX + rect.width * r * cos(angle),
                y: rect.midY + rect.height * r * sin(angle))
        }
        for n in 0..<6 {
            let a = CGFloat(n) * turn + 0.14
            let start = point(a - turn * 0.45, 0.457)
            if n == 0 { p.move(to: start) }
            p.addCurve(
                to: point(a + turn * 0.45, 0.457),
                control1: point(a - 0.247, 0.555), control2: point(a + 0.247, 0.555))
            p.addQuadCurve(to: point(a + turn * 0.55, 0.457), control: point(a + turn * 0.5, 0.444))
        }
        p.closeSubpath()
        return p
    }
}

/// A slow, slight float for a cloud at rest. It moves the finished drawing, so the glass isn't redrawn.
struct FlightBob: ViewModifier {
    let on: Bool
    @State private var driver = VoiceLight()
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        let still = reduced || !on
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { clock in
            let sample = driver.sample(
                time: clock.date.timeIntervalSinceReferenceDate, level: 0, live: false, paused: still, reduced: reduced)
            content.offset(y: reduced ? 0 : 2 * sin(sample.elapsed * 2.25))
        }
    }
}

struct FlightCloud: View {
    var symbol: String? = nil
    var level: Double = 0
    var live = false
    var moving = false
    var paused = false
    @State private var driver = VoiceLight()
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene

    var body: some View {
        let still = reduced || paused || scene != .active || !(live || moving)
        TimelineView(.animation(minimumInterval: live ? 1 / 30 : 1 / 18, paused: still)) { clock in
            let sample = driver.sample(
                time: clock.date.timeIntervalSinceReferenceDate, level: level,
                live: live, paused: still, reduced: reduced)
            let wave = still ? 0 : sin(sample.elapsed * 2.25)
            let power = reduced && live ? level : sample.amplitude
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                ZStack {
                    glass(side, wave, power)
                    if let symbol {
                        Image(systemName: symbol).font(
                            .system(size: side * 0.34, weight: .bold, design: .rounded)
                        )
                        .foregroundStyle(FlightPalette.ink)
                    } else {
                        FlightPointer().fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.01, green: 0.20, blue: 0.41),
                                    Color(red: 0.0, green: 0.025, blue: 0.26),
                                ],
                                startPoint: .topLeading, endPoint: .bottom)
                        )
                        .frame(width: side * 0.414, height: side * 0.414)
                        .shadow(color: Color.indigo.opacity(0.22), radius: side * 0.035, y: side * 0.033)
                    }
                }
                .frame(width: side, height: side)
                .scaleEffect(reduced ? 1 : 1 + 0.104 * power + 0.012 * wave)
                .offset(y: wave * side * 0.017)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Microphone level")
        .accessibilityValue("\(Int(level * 100)) percent").accessibilityHidden(!live)
    }

    private func glass(_ d: CGFloat, _ wave: Double, _ power: Double) -> some View {
        let pearl = CloudShape()
        let mint = Color(red: 0.12, green: 1, blue: 0.83)
        let pink = Color(red: 1, green: 0.57, blue: 0.89)
        let blue = Color(red: 0.22, green: 0.38, blue: 1)
        let rim = LinearGradient(
            colors: [.white, .white.opacity(0.21), .white.opacity(0.93), .white.opacity(0.50)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        return ZStack {
            LinearGradient(colors: [mint, .cyan, blue, pink], startPoint: .top, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [.cyan, .clear], center: UnitPoint(x: 0.74, y: 0.24),
                startRadius: 0, endRadius: d * 0.47)
            RadialGradient(
                colors: [Color(red: 0.08, green: 0.99, blue: 1), .clear],
                center: UnitPoint(x: 0.32 + wave * 0.13, y: 0.35 + power * 0.17),
                startRadius: 0, endRadius: d * 0.52)
            RadialGradient(
                colors: [pink, .clear], center: UnitPoint(x: 0.63, y: 0.93 - 0.1 * power),
                startRadius: 0, endRadius: d * 0.44)
            RadialGradient(
                colors: [.white.opacity(0.78), .white.opacity(0.25), .clear],
                center: UnitPoint(x: 0.33 + wave * 0.04, y: 0.12), startRadius: 0, endRadius: d * 0.165)
            RadialGradient(
                colors: [.white.opacity(0.59), .clear], center: UnitPoint(x: 0.8, y: 0.77),
                startRadius: 0, endRadius: d * 0.1)
            pearl.stroke(.white.opacity(0.8), lineWidth: d * 0.113).blur(radius: d * 0.042)
            pearl.stroke(blue.opacity(0.52), lineWidth: d * 0.038).blur(radius: d * 0.015)
            pearl.stroke(rim, lineWidth: d * 0.025).padding(d * 0.022).blur(radius: d * 0.009)
            pearl.stroke(.white.opacity(0.74), lineWidth: d * 0.011).padding(d * 0.021)
        }
        .clipShape(pearl)
        .overlay(pearl.stroke(blue.opacity(0.38), lineWidth: d * 0.005))
        .shadow(color: blue.opacity(0.20 + power * 0.25), radius: d * 0.13, y: d * 0.09)
    }
}
