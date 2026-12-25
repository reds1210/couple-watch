import Foundation

/// A daily period without disturbance, written `["23:00","07:30"]` on the wire.
///
/// The end may be before the start: the period then crosses midnight. Equal times mean no quiet hours at all.
public struct QuietHours: Sendable, Hashable {
    public var start: TimeOfDay
    public var end: TimeOfDay

    public init(from start: TimeOfDay, to end: TimeOfDay) {
        self.start = start
        self.end = end
    }

    /// Whether it is quiet at `time` for someone in `timeZone`. The end itself is no longer quiet.
    public func contains(_ time: Timestamp, in timeZone: TimeZone) -> Bool {
        end(at: time, in: timeZone) != nil
    }

    /// The end of the quiet hours that `time` falls into. nil when it is not quiet then.
    public func end(at time: Timestamp, in timeZone: TimeZone) -> Timestamp? {
        guard let period = period(around: time, in: timeZone), time < period.end else { return nil }
        return period.end
    }

    /// The next moment after `time` at which quiet hours begin or end. nil when there are none.
    public func nextChange(after time: Timestamp, in timeZone: TimeZone) -> Timestamp? {
        guard start != end else { return nil }
        let today = CalendarDay(time, in: timeZone)
        return (-1...2).flatMap { offset in
            let period = period(startingOn: today.adding(days: offset), in: timeZone)
            // A period that lies completely in an hour skipped by daylight saving time does not take place.
            return period.start < period.end ? [period.start, period.end] : []
        }
        .filter { $0 > time }.min()
    }

    /// The latest period that began at or before `time`, whether or not it is over.
    private func period(around time: Timestamp, in timeZone: TimeZone) -> (start: Timestamp, end: Timestamp)? {
        guard start != end else { return nil }
        let today = CalendarDay(time, in: timeZone)
        return [today, today.adding(days: -1)].lazy
            .map { period(startingOn: $0, in: timeZone) }
            .first { $0.start <= time }
    }

    /// Clocks that change give an hour twice or not at all. The period then lasts as long as it can: from the
    /// first time the clock shows the start until the last time it shows the end.
    private func period(startingOn day: CalendarDay, in timeZone: TimeZone) -> (start: Timestamp, end: Timestamp) {
        let endDay = end > start ? day : day.adding(days: 1)
        return (
            start: Timestamp(day, start, in: timeZone, choosing: .first),
            end: Timestamp(endDay, end, in: timeZone, choosing: .last)
        )
    }
}

extension QuietHours: Codable {
    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        start = try container.decode(TimeOfDay.self)
        end = try container.decode(TimeOfDay.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(start)
        try container.encode(end)
    }
}

extension Timestamp {
    enum Repetition {
        case first, last
    }

    /// The moment at which clocks in `timeZone` show this day and time.
    ///
    /// When clocks are set back, a time comes twice, and `repetition` selects one. When they are set forward, a
    /// time is skipped, and the result is the moment of the change.
    init(_ day: CalendarDay, _ time: TimeOfDay, in timeZone: TimeZone, choosing repetition: Repetition) {
        let local = Int64(day.dayNumber) * 86_400 + Int64(time.minutes) * 60
        func offset(at seconds: Int64) -> Int64 {
            Int64(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(seconds))))
        }
        // No zone is further than a day from GMT, so these are the offsets before and after a possible change.
        let before = offset(at: local - 86_400)
        let after = offset(at: local + 86_400)
        let matches = [local - before, local - after].filter { $0 + offset(at: $0) == local }
        if let match = repetition == .first ? matches.min() : matches.max() {
            self.init(match * 1000)
            return
        }
        // The time is skipped. Find the change between a moment before it and a moment after it.
        var early = local - max(before, after)
        var late = local - min(before, after)
        while late - early > 1 {
            let middle = early + (late - early) / 2
            if offset(at: middle) == before { early = middle } else { late = middle }
        }
        self.init(late * 1000)
    }
}

extension TimeOfDay {
    /// What a clock in `timeZone` shows at `time`, without the seconds.
    public init(_ time: Timestamp, in timeZone: TimeZone) {
        let localSeconds = time.wholeSeconds + Int64(timeZone.secondsFromGMT(for: time.date))
        self.init(minutesSinceMidnight: Int(localSeconds.flooredDivision(by: 86_400).remainder / 60))
    }
}
