import CoupleKit
import Observation
import WatchKit

/// Plays single haptics and a steady beat, and records whether heart rate samples stop meanwhile.
@MainActor
@Observable
final class HapticProbe {
    /// Names as in the API, because they are what the tester has to report.
    static let types: [(name: String, type: WKHapticType)] = [
        ("notification", .notification),
        ("directionUp", .directionUp),
        ("directionDown", .directionDown),
        ("success", .success),
        ("failure", .failure),
        ("retry", .retry),
        ("start", .start),
        ("stop", .stop),
        ("click", .click),
        ("navigationGenericManeuver", .navigationGenericManeuver),
        ("navigationLeftTurn", .navigationLeftTurn),
        ("navigationRightTurn", .navigationRightTurn),
        ("underwaterDepthPrompt", .underwaterDepthPrompt),
        ("underwaterDepthCriticalPrompt", .underwaterDepthCriticalPrompt),
    ]

    static let bpmRange = 40.0...180.0

    var bpm = 72.0
    /// Index into `types`, used for the beat.
    var beatType = 8
    private(set) var beats = 0
    private(set) var isBeating = false
    /// Heart rate samples that arrived during the last beat.
    private(set) var samplesDuringBeat = 0

    let heart: HeartRateProbe
    let mindfulness: MindfulnessSession
    private var beatTask: Task<Void, Never>?

    init(heart: HeartRateProbe, mindfulness: MindfulnessSession) {
        self.heart = heart
        self.mindfulness = mindfulness
    }

    func play(_ index: Int) {
        let (name, type) = Self.types[index]
        WKInterfaceDevice.current().play(type)
        log("single=\(name) app=\(WKApplication.shared().stateName)")
    }

    /// The tester's answer to whether the beat could be felt.
    func recordVerdict(felt: Bool) {
        log("verdict felt=\(felt) \(sessions)")
    }

    // MARK: Beat

    func toggleBeat() {
        if isBeating {
            beatTask?.cancel()
        } else {
            isBeating = true
            beatTask = Task { await playBeat() }
        }
    }

    private func playBeat() async {
        let clock = ContinuousClock()
        let samplesBefore = heart.meter.count
        beats = 0
        samplesDuringBeat = 0
        heart.setHapticsPlaying(true)
        log("beat start type=\(Self.types[beatType].name) bpm=\(Int(bpm)) \(sessions)")

        var next = clock.now
        var worstDelay = Duration.zero
        while !Task.isCancelled {
            let delay = next.duration(to: clock.now)
            if delay > .seconds(1) {
                // The app was suspended. Do not play the missed beats.
                log("beat suspended_ms=\(Int(delay / .milliseconds(1))) app=\(WKApplication.shared().stateName)")
                next = clock.now
            } else {
                worstDelay = max(worstDelay, delay)
            }
            WKInterfaceDevice.current().play(Self.types[beatType].type)
            beats += 1
            samplesDuringBeat = heart.meter.count - samplesBefore
            if beats.isMultiple(of: 20) {
                log("""
                    beat=\(beats) app=\(WKApplication.shared().stateName) \
                    delay_ms=\(Int(worstDelay / .milliseconds(1))) samples=\(samplesDuringBeat) \(sessions)
                    """)
                worstDelay = .zero
            }
            next = next.advanced(by: .seconds(60 / bpm))
            try? await clock.sleep(until: next, tolerance: .milliseconds(5))
        }

        log("beat stop beats=\(beats) samples=\(samplesDuringBeat) silence=\(heart.meter.silence(at: .now).probeSeconds)")
        heart.setHapticsPlaying(false)
        isBeating = false
    }

    private var sessions: String {
        "workout=\(heart.phase == .running) mindfulness=\(mindfulness.isRunning)"
    }

    private func log(_ message: String) {
        ProbeLog.shared.write(.haptics, message)
    }
}

/// The only kind of extended runtime session this app declares. It keeps the app frontmost with the wrist down.
@MainActor
@Observable
final class MindfulnessSession {
    private(set) var isRunning = false
    private var session: WKExtendedRuntimeSession?
    private var delegate: RuntimeSessionDelegate?

    func toggle() {
        if isRunning {
            session?.invalidate()
        } else {
            start()
        }
    }

    private func start() {
        let (events, continuation) = AsyncStream.makeStream(of: RuntimeSessionDelegate.Event.self)
        let delegate = RuntimeSessionDelegate(continuation: continuation)
        let session = WKExtendedRuntimeSession()
        session.delegate = delegate
        self.delegate = delegate
        self.session = session
        isRunning = true
        Task { [weak self] in
            for await event in events {
                self?.handle(event)
            }
            self?.isRunning = false
        }
        session.start()
    }

    private func handle(_ event: RuntimeSessionDelegate.Event) {
        let text = switch event {
        case .started: "started"
        case .willExpire: "will expire"
        case .ended(let reason, let error): "ended reason=\(reason) error=\(error ?? "-")"
        }
        ProbeLog.shared.write(.haptics, "mindfulness \(text) app=\(WKApplication.shared().stateName)")
    }
}

private final class RuntimeSessionDelegate: NSObject, WKExtendedRuntimeSessionDelegate, Sendable {
    enum Event: Sendable {
        case started
        case willExpire
        case ended(reason: Int, error: String?)
    }

    private let continuation: AsyncStream<Event>.Continuation

    init(continuation: AsyncStream<Event>.Continuation) {
        self.continuation = continuation
    }

    func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        continuation.yield(.started)
    }

    func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        continuation.yield(.willExpire)
    }

    func extendedRuntimeSession(
        _ extendedRuntimeSession: WKExtendedRuntimeSession,
        didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
        error: (any Error)?
    ) {
        continuation.yield(.ended(reason: reason.rawValue, error: error?.probeDescription))
        continuation.finish()
    }
}
