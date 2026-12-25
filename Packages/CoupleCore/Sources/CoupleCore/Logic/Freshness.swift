import Foundation

/// How long ago something was measured or happened, in the steps that people use.
public enum Freshness: Sendable, Hashable {
    /// Less than a minute, or in the future because two clocks do not agree.
    case justNow
    /// 1 to 59
    case minutes(Int)
    /// 1 to 23
    case hours(Int)
    /// 1 or more
    case days(Int)

    private static let minute: Milliseconds = 60_000
    private static let hour = 60 * minute
    private static let day = 24 * hour

    public init(of time: Timestamp, at now: Timestamp) {
        self.init(age: now - time)
    }

    public init(age: Milliseconds) {
        switch age {
        case ..<Self.minute: self = .justNow
        case ..<Self.hour: self = .minutes(Int(age / Self.minute))
        case ..<Self.day: self = .hours(Int(age / Self.hour))
        default: self = .days(Int(clamping: age / Self.day))
        }
    }

    /// When the text has to change next, for a timer or a widget timeline.
    public static func nextChange(of time: Timestamp, after now: Timestamp) -> Timestamp {
        let age = max(0, now - time)
        let step = age < hour ? minute : age < day ? hour : day
        return time + (age / step + 1) * step
    }
}
