import Foundation

/// Counts heart rate samples and measures the silence between them, across restarts of the workout session.
public struct SampleGapMeter: Equatable, Sendable {
    /// Silence after which a session counts as stuck. The protocol uses the same limit for the display.
    public static let stallLimit: TimeInterval = 15

    /// The sensor needs longer for the first value of a session.
    public static let firstSampleLimit: TimeInterval = 30

    public private(set) var count = 0
    public private(set) var restarts = 0
    public private(set) var longestGap: TimeInterval = 0
    /// Time from the start to the very first sample.
    public private(set) var firstSampleDelay: TimeInterval?
    public private(set) var lastArrival: Date?

    private let start: Date
    private var waitingSince: Date
    private var limit = Self.firstSampleLimit

    public init(start: Date) {
        self.start = start
        waitingSince = start
    }

    /// Returns the time since the previous sample, or since the start for the first one.
    @discardableResult
    public mutating func sampleArrived(at date: Date) -> TimeInterval {
        let gap = silence(at: date)
        if lastArrival == nil {
            firstSampleDelay = gap
        } else {
            longestGap = max(longestGap, gap)
        }
        count += 1
        lastArrival = date
        waitingSince = date
        limit = Self.stallLimit
        return gap
    }

    public mutating func sessionRestarted(at date: Date) {
        restarts += 1
        waitingSince = date
        limit = Self.firstSampleLimit
    }

    /// Starts the waiting time again, for example after haptics, which pause the measurement.
    public mutating func waitAgain(from date: Date) {
        waitingSince = date
    }

    /// Time without a value.
    public func silence(at date: Date) -> TimeInterval {
        date.timeIntervalSince(lastArrival ?? start)
    }

    /// Whether the session should be restarted.
    public func isStalled(at date: Date) -> Bool {
        date.timeIntervalSince(waitingSince) >= limit
    }
}
