import Foundation
import Synchronization

@testable import CoupleCore

/// A clock that stands still until somebody sleeps. No test ever waits for real time to pass.
final class TestClock: CoupleClock {
    private struct Sleeper {
        let end: Duration
        let alarm: AsyncStream<Never>.Continuation
    }

    private struct State {
        var now: Timestamp
        var uptime = Duration.zero
        var sleeps: [Duration] = []
        var sleepers: [Sleeper] = []
    }

    private let state: Mutex<State>
    /// True when sleeping should not end by itself: only `advance(by:)` or cancelling the task ends it.
    private let holdsSleeps: Bool

    init(now: Timestamp = 1_798_214_500_000, holdsSleeps: Bool = false) {
        state = Mutex(State(now: now))
        self.holdsSleeps = holdsSleeps
    }

    func now() -> Timestamp { state.withLock { $0.now } }

    func uptime() -> Duration { state.withLock { $0.uptime } }

    /// Every pause so far, in order.
    var sleeps: [Duration] { state.withLock { $0.sleeps } }

    func advance(by duration: Duration) {
        let awake = state.withLock { state in
            state.uptime += duration
            state.now = state.now + duration.wholeMilliseconds
            let uptime = state.uptime
            let awake = state.sleepers.filter { $0.end <= uptime }
            state.sleepers.removeAll { $0.end <= uptime }
            return awake
        }
        for sleeper in awake { sleeper.alarm.finish() }
    }

    func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
        guard holdsSleeps else {
            state.withLock { $0.sleeps.append(duration) }
            advance(by: duration)
            await Task.yield()
            return
        }
        let (stream, alarm) = AsyncStream.makeStream(of: Never.self)
        state.withLock {
            $0.sleepers.append(Sleeper(end: $0.uptime + duration, alarm: alarm))
            $0.sleeps.append(duration)
        }
        for await _ in stream {}
        try Task.checkCancellation()
    }
}

/// Always the same fraction, so that pauses can be predicted.
struct FixedRandomSource: RandomSource {
    var fraction = 0.0

    func nextFraction() -> Double { fraction }
}

/// Suspends for as long as the task is not cancelled.
func waitUntilCancelled() async {
    let (stream, continuation) = AsyncStream.makeStream(of: Never.self)
    for await _ in stream {}
    continuation.finish()
}
