import Foundation

/// Counts the days since two people became a couple. The first day is day 1.
public struct DaysTogether: Sendable, Hashable {
    /// A day with a round number.
    public struct Milestone: Sendable, Hashable {
        /// The number of the day, for example 100.
        public let count: Int
        public let date: CalendarDay
    }

    public let since: CalendarDay

    public init(since: CalendarDay) {
        self.since = since
    }

    /// The number of the day. nil before the first one.
    public func count(on day: CalendarDay) -> Int? {
        day < since ? nil : day - since + 1
    }

    /// The next day whose number is a multiple of `step`. It may be `day` itself.
    public func nextMilestone(onOrAfter day: CalendarDay, every step: Int = 100) -> Milestone {
        let step = max(1, step)
        let current = count(on: day) ?? 1
        let next = (current + step - 1) / step * step
        return Milestone(count: next, date: since.adding(days: next - 1))
    }

    /// The next anniversary, which is at least one year after the first day. It may be `day` itself.
    public func nextAnniversary(onOrAfter day: CalendarDay) -> Occurrence {
        since.nextOccurrence(onOrAfter: max(day, since.adding(days: 1)))
    }
}

/// One return of a yearly date.
public struct Occurrence: Sendable, Hashable {
    public let date: CalendarDay
    /// How many years after the original date it is. 0 for the original date itself.
    public let years: Int
}

extension CalendarDay {
    /// The next time this date comes around, counting from `day`, which may be the day itself.
    /// 29 February is celebrated on 28 February in years without a leap day.
    public func nextOccurrence(onOrAfter day: CalendarDay) -> Occurrence {
        let years = max(0, day.year - year)
        let candidate = anniversary(after: years)
        return candidate < day
            ? Occurrence(date: anniversary(after: years + 1), years: years + 1)
            : Occurrence(date: candidate, years: years)
    }

    private func anniversary(after years: Int) -> CalendarDay {
        CalendarDay(year: year + years, month: month, day: day)
            ?? CalendarDay(year: year + years, month: 2, day: 28)
            // Only after the year 9999.
            ?? adding(days: years * 365)
    }
}

extension SharedDates.Entry {
    /// The next time to celebrate this date, or nil when it was a single day that is over.
    public func nextOccurrence(onOrAfter day: CalendarDay) -> Occurrence? {
        if isYearly { return date.nextOccurrence(onOrAfter: day) }
        return date < day ? nil : Occurrence(date: date, years: 0)
    }
}
