import Foundation
import Testing
@testable import CoupleUI

struct TimeWordingTests {
    /// 26 December 2026, 22:09.
    private let now = Demo.now
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Demo.myTimeZone
        return calendar
    }()

    @Test(arguments: [
        (0.0, "剛剛"), (59, "剛剛"),
        (60, "1 分鐘前"), (180, "3 分鐘前"), (3599, "59 分鐘前"),
        (3600, "1 小時前"), (7200, "2 小時前"), (86_399, "23 小時前"),
        (86_400, "12/25"), (2 * 86_400, "12/24"), (400 * 86_400, "2025/11/21"),
    ] as [(TimeInterval, String)])
    func elapsedTime(seconds: TimeInterval, expected: String) {
        #expect(full(.moment(now.addingTimeInterval(-seconds))) == expected)
    }

    @Test func aFutureTimeIsNeverCalledRecent() {
        // Clocks of two devices differ by a few seconds.
        #expect(full(.moment(now.addingTimeInterval(5))) == "剛剛")
        #expect(full(.moment(now.addingTimeInterval(3600))) == "12/26")
    }

    @Test func compactTimesFitATableColumn() {
        #expect(compact(.moment(now.addingTimeInterval(-10))) == "剛剛")
        #expect(compact(.moment(now.addingTimeInterval(-12 * 60))) == "12 分")
        #expect(compact(.moment(now.addingTimeInterval(-2 * 3600))) == "2 時")
        #expect(compact(.moment(now.addingTimeInterval(-3 * 86_400))) == "12/23")
    }

    @Test func nightValuesNameTheNight() throws {
        let wokeUp = try date(day: 26, hour: 7, minute: 32)
        #expect(full(.morning(wokeUp: wokeUp)) == "今早")
        #expect(compact(.night(wokeUp: wokeUp)) == "昨晚")
    }

    @Test func nightValuesOfAnotherDayShowTheirAge() throws {
        let yesterday = try date(day: 25, hour: 7, minute: 32)
        #expect(full(.morning(wokeUp: yesterday)) == "12/25")
        #expect(full(.night(wokeUp: yesterday)) == "12/25")
        // Shortly after midnight the last morning was yesterday.
        let afterMidnight = try date(day: 27, hour: 0, minute: 30)
        let wokeUp = try date(day: 26, hour: 7, minute: 30)
        #expect(TimeWording.text(for: .morning(wokeUp: wokeUp), now: afterMidnight, calendar: calendar) == "17 小時前")
    }

    @Test func anAfternoonNapIsNotThisMorning() throws {
        let nap = try date(day: 26, hour: 16, minute: 9)
        #expect(full(.morning(wokeUp: nap)) == "6 小時前")
    }

    @Test func liveValuesCountSeconds() {
        #expect(live(secondsAgo: 0) == "剛剛")
        #expect(live(secondsAgo: 2) == "2 秒前")
        #expect(live(secondsAgo: 18) == "18 秒前")
        #expect(live(secondsAgo: 60) == "1 分鐘前")
        #expect(live(secondsAgo: -3) == "剛剛")
    }

    @Test func clockUsesTheTimeZoneAndTwentyFourHours() throws {
        #expect(TimeWording.clock(now, in: Demo.partnerTimeZone) == "23:09")
        #expect(TimeWording.clock(try date(day: 26, hour: 8, minute: 5), in: Demo.myTimeZone) == "08:05")
    }

    @Test(arguments: [(432, "7:12"), (5, "0:05"), (600, "10:00"), (-3, "0:00")])
    func duration(minutes: Int, expected: String) {
        #expect(TimeWording.duration(minutes: minutes) == expected)
    }

    private func full(_ time: MeasurementTime) -> String {
        TimeWording.text(for: time, now: now, calendar: calendar)
    }

    private func compact(_ time: MeasurementTime) -> String {
        TimeWording.text(for: time, now: now, length: .compact, calendar: calendar)
    }

    private func live(secondsAgo: TimeInterval) -> String {
        TimeWording.live(now.addingTimeInterval(-secondsAgo), now: now, calendar: calendar)
    }

    private func date(day: Int, hour: Int, minute: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }
}
