import Foundation
import Testing

@testable import CoupleCore

private func zone(_ name: String) throws -> TimeZone {
    try #require(TimeZone(identifier: name))
}

private func hours(_ start: String, _ end: String) throws -> QuietHours {
    try QuietHours(from: #require(TimeOfDay(start)), to: #require(TimeOfDay(end)))
}

/// A moment given in UTC, for example `2026-10-25 00:30`.
private func utc(_ text: String) throws -> Timestamp {
    let parts = text.split(separator: " ").map(String.init)
    let day = try #require(CalendarDay(parts[0]))
    let time = try #require(TimeOfDay(parts[1]))
    return Timestamp((Milliseconds(day.dayNumber) * 1_440 + Milliseconds(time.minutes)) * 60_000)
}

private func day(_ text: String) throws -> CalendarDay {
    try #require(CalendarDay(text))
}

@Suite struct QuietHoursTests {
    @Test func acrossMidnight() throws {
        let quiet = try hours("23:00", "07:30")
        let taipei = try zone("Asia/Taipei")
        // Eight hours ahead of UTC all year.
        #expect(!quiet.contains(try utc("2026-12-26 14:59"), in: taipei))
        #expect(quiet.contains(try utc("2026-12-26 15:00"), in: taipei))
        #expect(quiet.contains(try utc("2026-12-26 16:00"), in: taipei))
        #expect(quiet.contains(try utc("2026-12-26 23:29"), in: taipei))
        #expect(!quiet.contains(try utc("2026-12-26 23:30"), in: taipei))
        #expect(!quiet.contains(try utc("2026-12-26 04:00"), in: taipei))
        // The same moment on another clock.
        #expect(!quiet.contains(try utc("2026-12-26 15:00"), in: try zone("Europe/Berlin")))
    }

    @Test func withinOneDay() throws {
        let nap = try hours("13:00", "14:00")
        let zone = try zone("UTC")
        #expect(!nap.contains(try utc("2026-06-01 12:59"), in: zone))
        #expect(nap.contains(try utc("2026-06-01 13:00"), in: zone))
        #expect(!nap.contains(try utc("2026-06-01 14:00"), in: zone))
        #expect(!nap.contains(try utc("2026-06-01 00:00"), in: zone))
    }

    @Test func theEndOfTheCurrentPeriod() throws {
        let quiet = try hours("23:00", "07:30")
        let taipei = try zone("Asia/Taipei")
        #expect(quiet.end(at: try utc("2026-12-26 14:59"), in: taipei) == nil)
        for time in ["2026-12-26 15:00", "2026-12-26 16:00", "2026-12-26 23:29"] {
            #expect(quiet.end(at: try utc(time), in: taipei) == (try utc("2026-12-26 23:30")), "\(time)")
        }
        #expect(quiet.end(at: try utc("2026-12-26 23:30"), in: taipei) == nil)
        // In Berlin the night of the change is an hour longer.
        let berlin = try zone("Europe/Berlin")
        #expect(quiet.end(at: try utc("2026-10-24 21:00"), in: berlin) == (try utc("2026-10-25 06:30")))
        #expect(quiet.end(at: try utc("2026-10-23 21:00"), in: berlin) == (try utc("2026-10-24 05:30")))
    }

    @Test func equalTimesMeanNone() throws {
        let none = try hours("08:00", "08:00")
        #expect(!none.contains(try utc("2026-06-01 08:00"), in: try zone("UTC")))
        #expect(none.end(at: try utc("2026-06-01 08:00"), in: try zone("UTC")) == nil)
        #expect(none.nextChange(after: try utc("2026-06-01 08:00"), in: try zone("UTC")) == nil)
    }

    @Test func nextChange() throws {
        let quiet = try hours("23:00", "07:30")
        let zone = try zone("UTC")
        #expect(quiet.nextChange(after: try utc("2026-06-01 12:00"), in: zone) == (try utc("2026-06-01 23:00")))
        #expect(quiet.nextChange(after: try utc("2026-06-01 23:00"), in: zone) == (try utc("2026-06-02 07:30")))
        #expect(quiet.nextChange(after: try utc("2026-06-02 03:00"), in: zone) == (try utc("2026-06-02 07:30")))
        #expect(quiet.nextChange(after: try utc("2026-06-02 07:30"), in: zone) == (try utc("2026-06-02 23:00")))
    }

    /// 2026-10-25, 01:00 UTC: clocks in Berlin go back from 03:00 to 02:00.
    @Test func whenClocksGoBack() throws {
        let berlin = try zone("Europe/Berlin")
        // The night is one hour longer.
        let night = try hours("23:00", "07:00")
        #expect(night.contains(try utc("2026-10-24 21:00"), in: berlin))
        #expect(night.contains(try utc("2026-10-25 05:59"), in: berlin))
        #expect(!night.contains(try utc("2026-10-25 06:00"), in: berlin))

        // 02:30 comes twice. A period that begins then begins with the first one and does not stop in between.
        let late = try hours("02:30", "06:00")
        #expect(!late.contains(try utc("2026-10-25 00:29"), in: berlin))
        for time in ["2026-10-25 00:30", "2026-10-25 01:00", "2026-10-25 01:29", "2026-10-25 04:59"] {
            #expect(late.contains(try utc(time), in: berlin), "\(time)")
        }
        #expect(!late.contains(try utc("2026-10-25 05:00"), in: berlin))

        // One that ends then ends with the second one.
        let early = try hours("23:00", "02:30")
        for time in ["2026-10-24 21:00", "2026-10-25 00:30", "2026-10-25 01:29"] {
            #expect(early.contains(try utc(time), in: berlin), "\(time)")
        }
        #expect(!early.contains(try utc("2026-10-25 01:30"), in: berlin))
        #expect(early.nextChange(after: try utc("2026-10-25 00:30"), in: berlin) == (try utc("2026-10-25 01:30")))
    }

    /// 2026-03-29, 01:00 UTC: clocks in Berlin go forward from 02:00 to 03:00.
    @Test func whenClocksGoForward() throws {
        let berlin = try zone("Europe/Berlin")
        let change = try utc("2026-03-29 01:00")
        // 02:30 does not exist on this day. The change takes its place.
        let early = try hours("23:00", "02:30")
        #expect(early.contains(change - 1, in: berlin))
        #expect(!early.contains(change, in: berlin))
        #expect(early.nextChange(after: change - 60_000, in: berlin) == change)

        let late = try hours("02:30", "06:00")
        #expect(!late.contains(change - 1, in: berlin))
        #expect(late.contains(change, in: berlin))
        #expect(!late.contains(try utc("2026-03-29 04:00"), in: berlin))

        // A period inside the missing hour does not take place, but the next day it does.
        let missing = try hours("02:10", "02:50")
        #expect(!missing.contains(change - 1, in: berlin))
        #expect(!missing.contains(change, in: berlin))
        #expect(missing.nextChange(after: change - 60_000, in: berlin) == (try utc("2026-03-30 00:10")))
    }

    /// Goes through a year, with zones that change by an hour, by half an hour, and never.
    @Test(arguments: ["Europe/Berlin", "America/New_York", "Australia/Lord_Howe", "Asia/Taipei", "Pacific/Chatham"])
    func agreesWithTheClockOnTheWall(_ name: String) throws {
        let zone = try zone(name)
        let start = try utc("2026-01-01 00:00")
        let minute: Milliseconds = 60_000
        // Different times all year round, and every five minutes on the days on which the clocks change.
        var times = (0..<1_200).map { start + Milliseconds($0) * 437 * minute }
        for day in 0..<365 {
            let begin = start + Milliseconds(day) * 1_440 * minute
            let end = begin + 1_440 * minute
            guard zone.secondsFromGMT(for: begin.date) != zone.secondsFromGMT(for: end.date) else { continue }
            times += (-288..<576).map { begin + Milliseconds($0) * 5 * minute }
        }
        for quiet in [try hours("23:00", "07:30"), try hours("01:45", "02:15"), try hours("12:00", "11:00")] {
            let disagreements = times.filter { time in
                let clock = TimeOfDay(time, in: zone)
                let isAfterStart = clock >= quiet.start
                let isBeforeEnd = clock < quiet.end
                let expected = quiet.start < quiet.end ? isAfterStart && isBeforeEnd : isAfterStart || isBeforeEnd
                return quiet.contains(time, in: zone) != expected
            }
            // Only within an hour that comes twice may the result differ from the time on the clock.
            #expect(disagreements.count <= 12, "\(quiet.start) to \(quiet.end)")
        }
    }

    @Test func nextChangeIsWhereTheAnswerChanges() throws {
        let zone = try zone("Europe/Berlin")
        let quiet = try hours("22:15", "06:45")
        var time = try utc("2026-01-01 00:00")
        for _ in 0..<800 {
            let next = try #require(quiet.nextChange(after: time, in: zone))
            #expect(next > time && next - time < 24 * 3_600_000)
            #expect(quiet.contains(next - 1, in: zone) != quiet.contains(next, in: zone))
            #expect(quiet.contains(next - 1, in: zone) == quiet.contains(time, in: zone))
            time = next
        }
    }

    @Test func wireFormat() throws {
        let quiet = try hours("23:00", "07:30")
        #expect(String(decoding: try WireJSON.encode(quiet), as: UTF8.self) == #"["23:00","07:30"]"#)
        #expect(try WireJSON.decode(QuietHours.self, from: Data(#"["23:00","07:30"]"#.utf8)) == quiet)
        for text in ["[]", #"["23:00"]"#, #"["23:00","7:30"]"#, #""23:00""#] {
            #expect(throws: (any Error).self) { try WireJSON.decode(QuietHours.self, from: Data(text.utf8)) }
        }
    }
}

@Suite struct CyclePredictorTests {
    /// First days with these numbers of days between them.
    private func starts(_ lengths: [Int]) throws -> [CalendarDay] {
        lengths.reduce(into: [try day("2026-01-01")]) { $0.append($0[$0.count - 1].adding(days: $1)) }
    }

    private func nextLength(_ lengths: [Int]) throws -> Int? {
        let starts = try starts(lengths)
        return CyclePredictor.predict(from: starts).map { $0.start - starts[starts.count - 1] }
    }

    @Test func regularCycles() throws {
        let prediction = try #require(CyclePredictor.predict(from: try starts([28, 28, 28, 28])))
        #expect(prediction.start == (try starts([28, 28, 28, 28, 28])).last)
        #expect(prediction.range == 2)
        #expect(prediction.latest - prediction.earliest == 4)
    }

    @Test func tooLittleData() throws {
        #expect(CyclePredictor.predict(from: []) == nil)
        #expect(CyclePredictor.predict(from: try starts([])) == nil)
        #expect(CyclePredictor.predict(from: try starts([28])) == nil)
        #expect(CyclePredictor.predict(from: try starts([28, 30])) != nil)
        // Two cycles that contradict each other say nothing.
        #expect(CyclePredictor.predict(from: try starts([24, 90])) == nil)
    }

    @Test func outliersDoNotCount() throws {
        // Someone forgot to enter one period.
        #expect(try nextLength([28, 29, 57, 28, 27]) == 28)
        // Spotting between two periods.
        #expect(try nextLength([28, 5, 23, 28, 28]) == 28)
        #expect(try nextLength([28, 28, 28, 200]) == 28)
    }

    @Test func orderAndRepetitionsDoNotMatter() throws {
        let starts = try starts([27, 29, 28])
        let expected = CyclePredictor.predict(from: starts)
        #expect(expected != nil)
        #expect(CyclePredictor.predict(from: starts.reversed() + starts) == expected)
    }

    @Test func irregularCyclesAreLessCertain() throws {
        let regular = try #require(CyclePredictor.predict(from: try starts([28, 28, 29, 28, 28, 27])))
        let irregular = try #require(CyclePredictor.predict(from: try starts([24, 33, 27, 34, 25, 31])))
        #expect(regular.range < irregular.range)
        #expect(irregular.range <= 10)
    }

    @Test func oldCyclesAreForgotten() throws {
        #expect(try nextLength([Int](repeating: 34, count: 20) + [Int](repeating: 27, count: 12)) == 27)
    }

    @Test func wireFormat() throws {
        let prediction = CyclePrediction(start: try day("2026-12-29"), range: 3)
        let text = #"{"range":3,"start":"2026-12-29"}"#
        #expect(String(decoding: try WireJSON.encode(prediction), as: UTF8.self) == text)
        #expect(try WireJSON.decode(CyclePrediction.self, from: Data(text.utf8)) == prediction)
        #expect(CyclePrediction(start: try day("2026-12-29"), range: -4).range == 0)
    }
}

@Suite struct DaysTogetherTests {
    @Test func theFirstDayIsDayOne() throws {
        let days = DaysTogether(since: try day("2024-05-20"))
        #expect(days.count(on: try day("2024-05-19")) == nil)
        #expect(days.count(on: try day("2024-05-20")) == 1)
        #expect(days.count(on: try day("2024-05-21")) == 2)
        #expect(days.count(on: try day("2025-05-20")) == 366)
    }

    @Test func milestones() throws {
        let days = DaysTogether(since: try day("2024-05-20"))
        let first = days.nextMilestone(onOrAfter: try day("2024-05-20"))
        #expect(first.count == 100)
        #expect(first.date == (try day("2024-08-27")))
        #expect(days.count(on: first.date) == 100)
        // On the day itself it is today, the day after it is the next one.
        #expect(days.nextMilestone(onOrAfter: first.date) == first)
        #expect(days.nextMilestone(onOrAfter: first.date.adding(days: 1)).count == 200)
        #expect(days.nextMilestone(onOrAfter: try day("2020-01-01")) == first)
        #expect(days.nextMilestone(onOrAfter: try day("2024-05-20"), every: 7).count == 7)
        #expect(days.nextMilestone(onOrAfter: try day("2024-05-20"), every: 0).count == 1)
    }

    @Test func anniversaries() throws {
        let days = DaysTogether(since: try day("2024-05-20"))
        #expect(
            days.nextAnniversary(onOrAfter: try day("2024-05-20"))
                == Occurrence(date: try day("2025-05-20"), years: 1))
        #expect(
            days.nextAnniversary(onOrAfter: try day("2025-05-20"))
                == Occurrence(date: try day("2025-05-20"), years: 1))
        #expect(
            days.nextAnniversary(onOrAfter: try day("2025-05-21"))
                == Occurrence(date: try day("2026-05-20"), years: 2))
        #expect(
            days.nextAnniversary(onOrAfter: try day("2020-01-01"))
                == Occurrence(date: try day("2025-05-20"), years: 1))
    }

    @Test func leapDay() throws {
        let leapDay = try day("2024-02-29")
        #expect(
            leapDay.nextOccurrence(onOrAfter: try day("2024-03-01"))
                == Occurrence(date: try day("2025-02-28"), years: 1))
        #expect(
            leapDay.nextOccurrence(onOrAfter: try day("2025-03-01"))
                == Occurrence(date: try day("2026-02-28"), years: 2))
        #expect(
            leapDay.nextOccurrence(onOrAfter: try day("2027-12-31"))
                == Occurrence(date: try day("2028-02-29"), years: 4))
        #expect(
            leapDay.nextOccurrence(onOrAfter: try day("2028-02-29"))
                == Occurrence(date: try day("2028-02-29"), years: 4))
    }

    @Test func entries() throws {
        let birthday = SharedDates.Entry(name: "Birthday", date: try day("1999-12-30"), isYearly: true)
        #expect(
            birthday.nextOccurrence(onOrAfter: try day("2026-12-31"))
                == Occurrence(date: try day("2027-12-30"), years: 28))
        let trip = SharedDates.Entry(name: "Trip", date: try day("2027-03-01"), isYearly: false)
        #expect(
            trip.nextOccurrence(onOrAfter: try day("2026-12-31"))
                == Occurrence(date: try day("2027-03-01"), years: 0))
        #expect(trip.nextOccurrence(onOrAfter: try day("2027-03-02")) == nil)
        // A yearly date that begins in the future.
        let party = SharedDates.Entry(name: "Party", date: try day("2030-06-01"), isYearly: true)
        #expect(
            party.nextOccurrence(onOrAfter: try day("2026-12-31"))
                == Occurrence(date: try day("2030-06-01"), years: 0))
    }
}
