import Foundation

/// The time source of `SyncEngine` and `LiveChannel`. Tests replace it, so that they never have to wait.
public protocol CoupleClock: Sendable {
    /// The time that this device believes it is.
    func now() -> Timestamp
    /// Time since an arbitrary start. It never jumps when the user or the network corrects the clock.
    func uptime() -> Duration
    /// Returns after `duration`, or throws `CancellationError` when the task is cancelled earlier.
    func sleep(for duration: Duration) async throws
}

/// The real time.
public struct SystemCoupleClock: CoupleClock {
    private let start = ContinuousClock.now

    public init() {}

    public func now() -> Timestamp {
        Timestamp(Date())
    }

    public func uptime() -> Duration {
        start.duration(to: .now)
    }

    public func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

/// The source of the random part in pauses. It is never used for keys or identifiers.
public protocol RandomSource: Sendable {
    /// A number from 0 up to, but not including, 1.
    func nextFraction() -> Double
}

/// Real randomness.
public struct SystemRandomSource: RandomSource {
    public init() {}

    public func nextFraction() -> Double {
        Double.random(in: 0..<1)
    }
}

/// Growing pauses between repeated attempts. Half of each pause is random, so that the four devices of a
/// pair do not all come back at the same moment.
public struct Backoff: Sendable, Hashable {
    /// The longest first pause, in seconds.
    public var first: Double
    /// The longest pause of all, in seconds.
    public var maximum: Double
    /// Attempts that failed since the last success.
    public private(set) var failures = 0

    public init(first: Double = 1, maximum: Double = 60) {
        self.first = first
        self.maximum = maximum
    }

    /// Counts one more failure and returns the pause before the next attempt.
    public mutating func next(using random: some RandomSource) -> Duration {
        // Doubling 30 times is beyond any sensible maximum and still far from overflowing.
        let limit = min(maximum, first * Double(1 << min(failures, 30)))
        failures += 1
        return .milliseconds(Milliseconds((limit / 2 + limit / 2 * random.nextFraction()) * 1000))
    }

    /// Call it after a success.
    public mutating func reset() {
        failures = 0
    }
}
