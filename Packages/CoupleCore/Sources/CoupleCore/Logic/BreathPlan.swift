import Foundation

/// Breathing in step: both devices calculate the same phase from the server time.
public struct BreathPlan: Sendable, Hashable {
    public enum Phase: Sendable, Hashable {
        /// Before the common start.
        case countdown
        case inhale
        case holdFull
        case exhale
        case holdEmpty
    }

    /// What is happening at one moment.
    public struct Moment: Sendable, Hashable {
        public let phase: Phase
        /// How much of the phase has passed, 0...1. Always 0 during the countdown.
        public let progress: Double
        /// Milliseconds until the next phase.
        public let remaining: Milliseconds
        /// Completed breaths.
        public let breaths: Int
        /// How full the lungs are, 0...1: the size of a circle that grows and shrinks.
        public let fullness: Double
    }

    /// The first breath begins at this server time.
    public let start: Timestamp
    /// Milliseconds for breathing in, holding, breathing out and, optionally, holding again.
    public let pattern: [Milliseconds]

    /// Returns nil unless there are three or four phases of at most 30 seconds, and both breathing in and
    /// breathing out take at least one second.
    public init?(start: Timestamp, pattern: [Milliseconds]) {
        guard (3...4).contains(pattern.count), pattern.allSatisfy({ (0...30_000).contains($0) }),
            pattern[0] >= 1_000, pattern[2] >= 1_000
        else { return nil }
        self.start = start
        self.pattern = pattern
    }

    /// The length of one breath.
    public var length: Milliseconds { pattern.reduce(0, +) }

    /// What to show at a server time. Convert the device time with `ServerClock.serverTime(at:)` first.
    public func moment(at serverTime: Timestamp) -> Moment {
        let elapsed = serverTime - start
        guard elapsed >= 0 else {
            return Moment(phase: .countdown, progress: 0, remaining: -elapsed, breaths: 0, fullness: 0)
        }
        let breaths = Int(clamping: elapsed / length)
        var rest = elapsed % length
        let phases: [Phase] = [.inhale, .holdFull, .exhale, .holdEmpty]
        for (phase, duration) in zip(phases, pattern) {
            guard rest >= duration else {
                let progress = Double(rest) / Double(duration)
                return Moment(
                    phase: phase, progress: progress, remaining: duration - rest, breaths: breaths,
                    fullness: Self.fullness(in: phase, progress))
            }
            rest -= duration
        }
        // Not reached: `rest` is smaller than the sum of all phases.
        return Moment(phase: .inhale, progress: 0, remaining: pattern[0], breaths: breaths, fullness: 0)
    }

    private static func fullness(in phase: Phase, _ progress: Double) -> Double {
        switch phase {
        case .inhale: return progress
        case .holdFull: return 1
        case .exhale: return 1 - progress
        case .countdown, .holdEmpty: return 0
        }
    }
}
