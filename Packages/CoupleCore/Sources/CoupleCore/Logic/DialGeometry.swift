import Foundation

/// Angles and lengths for round dials, rings and small charts.
///
/// All angles are degrees, clockwise from the top.
public enum DialGeometry {
    /// A clock face. Midnight, and on the 12-hour face also noon, is at the top.
    public enum Dial: Sendable, Hashable {
        case twentyFourHours, twelveHours

        fileprivate var minutes: Int { self == .twentyFourHours ? 24 * 60 : 12 * 60 }
    }

    /// A part of a ring.
    public struct Arc: Sendable, Hashable {
        /// 0..<360
        public let start: Double
        /// How far it goes clockwise, 0...360.
        public let sweep: Double

        /// The angle of the other end. It is above 360 when the arc passes the top.
        public var end: Double { start + sweep }
    }

    /// The angle of a time on a clock face, 0..<360.
    public static func angle(of time: TimeOfDay, on dial: Dial) -> Double {
        angle(ofFraction: Double(time.minutes % dial.minutes) / Double(dial.minutes))
    }

    /// The angle for a part of any ring: 0 is the top, 0.25 the right side, and 1 a full turn (360).
    /// Values outside 0...1 go on in the same way, so a goal that was exceeded passes the top.
    public static func angle(ofFraction fraction: Double) -> Double {
        fraction.isFinite ? fraction * 360 : 0
    }

    /// The arc between two times. An end before the start means the next day, so the arc crosses midnight.
    ///
    /// Equal times give an empty arc. On a 12-hour face, half a day and more fills the whole ring.
    public static func arc(from start: TimeOfDay, to end: TimeOfDay, on dial: Dial) -> Arc {
        let length = (end.minutes - start.minutes + 24 * 60) % (24 * 60)
        return Arc(
            start: angle(of: start, on: dial),
            sweep: min(360, angle(ofFraction: Double(length) / Double(dial.minutes))))
    }

    /// The heights of a bar chart, 0...1. The highest bar is 1; without any steps all of them are 0.
    public static func barHeights(of steps: [Int]) -> [Double] {
        let highest = max(steps.max() ?? 0, 1)
        return steps.map { Double(max($0, 0)) / Double(highest) }
    }

    /// Where today's value lies between the lowest and the highest value of the last days: 0 is the lowest and
    /// 1 the highest. A value outside is moved to the nearer end.
    ///
    /// Returns nil with fewer than two days. When all days are the same, that value is in the middle.
    public static func position(of today: Double, among days: [Double]) -> Double? {
        let known = days.filter(\.isFinite)
        guard today.isFinite, known.count >= 2, let lowest = known.min(), let highest = known.max()
        else { return nil }
        guard highest > lowest else { return today == lowest ? 0.5 : today > lowest ? 1 : 0 }
        return min(max((today - lowest) / (highest - lowest), 0), 1)
    }
}

extension HourlySteps {
    /// The height of each of the 24 bars, 0...1.
    public var barHeights: [Double] { DialGeometry.barHeights(of: steps) }
}
