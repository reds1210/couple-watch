import Foundation

/// Part of a day in hours since midnight. An end that is smaller than the start lies on the next day: 23.5 to 7.
public struct HourSpan: Sendable, Equatable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    public var length: Double { end >= start ? end - start : end - start + 24 }
}

/// What the 24-hour dial shows. All hours are in the partner's local time. Everything is optional: a `nil` or an empty
/// list draws nothing, which is what a value that is not shared or not known has to look like.
public struct DayDialModel: Sendable, Equatable {
    /// A touch, mood, voice message and so on.
    public struct Mark: Sendable, Equatable {
        public enum Direction: Sendable {
            /// From the partner: a solid red dot.
            case received
            /// From me: a hollow cream dot.
            case sent
        }

        public var hour: Double
        public var direction: Direction

        public init(hour: Double, direction: Direction) {
            self.hour = hour
            self.direction = direction
        }
    }

    /// The red hand.
    public var partnerHour: Double?
    /// The small triangle on the edge. It is hidden behind the hand when both are in the same time zone.
    public var myHour: Double?
    public var sleep: [HourSpan]
    /// Steps for each hour of the partner's day, 24 numbers. Hours that are still to come are 0.
    public var hourlySteps: [Int]
    public var marks: [Mark]

    public init(
        partnerHour: Double? = nil,
        myHour: Double? = nil,
        sleep: [HourSpan] = [],
        hourlySteps: [Int] = [],
        marks: [Mark] = []
    ) {
        self.partnerHour = partnerHour
        self.myHour = myHour
        self.sleep = sleep
        self.hourlySteps = hourlySteps
        self.marks = marks
    }

    /// Steps of each hour relative to the busiest hour, from 0 to 1.
    var activity: [Double] {
        guard let most = hourlySteps.max(), most > 0 else { return [] }
        return hourlySteps.prefix(24).map { Double(max($0, 0)) / Double(most) }
    }

    /// Hours since midnight on the clock on the wall in a time zone.
    public static func hour(of date: Date, in timeZone: TimeZone) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minutes = Double(parts.minute ?? 0) + Double(parts.second ?? 0) / 60
        return Double(parts.hour ?? 0) + minutes / 60
    }
}
