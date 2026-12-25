import Foundation

/// Takes the shared microphone: 48 kHz mono Int16.
protocol VoiceInput: AnyObject {
    func pushPCM(_ pcm: Data)
    var deliveredFrames: UInt { get }
    var droppedFrames: UInt { get }
}
extension SoloAudio: VoiceInput {}

/// What came of handing one gesture to the phone.
enum GestureReceipt: Equatable {
    /// Handed over. Never send it again.
    case sent
    /// Definitely not sent (blocked, busy or the screen changed first). Safe to retry.
    case notSent
    /// Handed over but the receipt was lost; it may have taken effect.
    /// Never retry automatically.
    case uncertain
}

/// Whoever is on the other end of a call. FlightLive owns the phone and the
/// sharing, and decides whether a step reaches the screen. A call only asks.
@MainActor protocol PhoneCall: AnyObject {
    var voice: any VoiceInput { get }
    var alive: Bool { get }
    /// Whether dialling again could help after this call dropped.
    var mayRejoin: Bool { get }
    /// Fixed names and counts for the report. Never contents.
    var counters: [String: Int] { get }
    var errors: Int { get }
    /// When it last worked on something its owner asked for.
    var busyAt: Double { get }
    /// How loud its own voice is right now, for the orb. Zero if it has none.
    var speechLevel: Float { get }

    /// The screen and sound still arrive.
    var valid: (() -> Bool)? { get set }
    /// Taps can be sent right now. False while the controls are being repaired.
    var clear: (() -> Bool)? { get set }
    var perform: ((Gesture) async throws -> GestureReceipt)? { get set }
    var onConnected: (() async throws -> Void)? { get set }
    var onAnswer: ((String) -> Void)? { get set }
    var onAsk: ((OwnerAsk) async -> Bool)? { get set }
    var onAsked: ((OwnerAsk) -> Void)? { get set }
    var onStep: ((SessionStep) -> Void)? { get set }
    var onFrame: (() -> Void)? { get set }
    var onError: ((FlightFault?) -> Void)? { get set }
    var onHangup: (() -> Void)? { get set }
    var onTrouble: ((String) -> Void)? { get set }
    /// Voice stop/resume, so the in-app Pause button stays in sync.
    var onPauseChange: ((Bool) -> Void)? { get set }
    /// Called once the current question is actually answered (voice, button, notification).
    var onAskResolved: ((UUID) -> Void)? { get set }
    /// True while SkyDive's own question is being read aloud.
    var questionPlaying: (() -> Bool)? { get set }
    /// True when SkyDive itself is in the foreground during a live call.
    var needsReturnHome: (() -> Bool)? { get set }
    /// True when a task from the owner is actively running.
    var hasActiveWork: Bool { get }
    /// Stopped by a voice stop phrase. A typed task or Resume lifts it.
    var stoppedByVoice: Bool { get }

    /// Returns when the call is over. `earlier` is set when it is dialled again.
    func connect(account: GlideAccount, capture: PhoneCapture, earlier: String?) async throws
    /// Takes over what a dropped call knew.
    func resume(after previous: any PhoneCall)
    /// Turns on the microphone, once another app is in front.
    func arm()
    /// Another app or screen is in front since `time`.
    func changeView(_ revision: UInt64, after time: Double)
    /// Steps planned before now no longer count.
    func fence()
    /// Owner paused: stop listening and acting, keep the line and sharing.
    func setPaused(_ paused: Bool)
    func say(_ text: String) -> Bool
    func answer(_ id: UUID, _ yes: Bool)
    func close()
}
extension PhoneCall {
    func resume(after previous: any PhoneCall) {}
    func setPaused(_ paused: Bool) {}
    var onPauseChange: ((Bool) -> Void)? { get { nil } set {} }
    var stoppedByVoice: Bool { false }
    var speechLevel: Float { 0 }
    var onAskResolved: ((UUID) -> Void)? { get { nil } set {} }
    var questionPlaying: (() -> Bool)? { get { nil } set {} }
    var needsReturnHome: (() -> Bool)? { get { nil } set {} }
    var hasActiveWork: Bool { false }
}
extension PhoneSession: PhoneCall {
    var voice: any VoiceInput { input }
    var clear: (() -> Bool)? { get { nil } set {} }
}
