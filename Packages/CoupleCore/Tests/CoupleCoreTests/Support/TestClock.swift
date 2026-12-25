import Foundation
import Synchronization

@testable import CoupleCore

/// A clock that stands still until somebody sleeps. No test ever waits for real time to pass.
final class TestClock: CoupleClock {
    private struct State {
        var now: Timestamp
        var uptime = Duration.zero
        var sleeps: [Duration] = []
    }

    private let state: Mutex<State>
    /// True when sleeping should not end by itself: only cancelling the task ends it.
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
        state.withLock {
            $0.uptime += duration
            $0.now = $0.now + duration.wholeMilliseconds
        }
    }

    func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
        state.withLock { $0.sleeps.append(duration) }
        if holdsSleeps {
            await waitUntilCancelled()
            throw CancellationError()
        }
        advance(by: duration)
        await Task.yield()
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
