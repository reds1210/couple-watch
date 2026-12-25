import Foundation
import Testing
@testable import CoupleUI

struct DayDialModelTests {
    @Test func hourComesFromTheClockInTheTimeZone() {
        #expect(abs(DayDialModel.hour(of: Demo.now, in: Demo.partnerTimeZone) - 23.15) < 1e-6)
        #expect(abs(DayDialModel.hour(of: Demo.now, in: Demo.myTimeZone) - 22.15) < 1e-6)
    }

    @Test func aNightMayStartBeforeMidnight() {
        #expect(HourSpan(start: 23.5, end: 7).length == 7.5)
        #expect(HourSpan(start: 0.5, end: 7).length == 6.5)
        #expect(HourSpan(start: 3, end: 3).length == 0)
    }

    @Test func activityIsRelativeToTheBusiestHour() {
        #expect(DayDialModel(hourlySteps: [0, 50, 200]).activity == [0, 0.25, 1])
        #expect(DayDialModel(hourlySteps: [0, 0, 0]).activity.isEmpty)
        #expect(DayDialModel(hourlySteps: []).activity.isEmpty)
        #expect(DayDialModel(hourlySteps: [Int](repeating: 1, count: 30)).activity.count == 24)
        #expect(Demo.dayDial.hourlySteps.reduce(0, +) == 6120)
    }

    @Test @MainActor func animationMovesOnlyHandsThatExist() {
        var dial = DayDial(DayDialModel(partnerHour: 23))
        dial.animatableData.first = 25
        dial.animatableData.second = 4
        #expect(dial.model.partnerHour == 25)
        #expect(dial.model.myHour == nil)
    }
}

struct RingDialUsesTests {
    @Test func rhythmPutsTapsOnARingOfSixSeconds() throws {
        let model = RingDialModel.rhythm(taps: [0, 1.5, 3], elapsed: 4.5)
        #expect(model.dots.map(\.position) == [0, 0.25, 0.5])
        #expect(model.hands.map(\.position) == [0.75])
        #expect(model.arcs.map(\.end) == [0.75])
        #expect(RingDialModel.rhythm(taps: [0], elapsed: 9).hands.map(\.position) == [1])
        #expect(RingDialModel.rhythm(taps: [], elapsed: nil).hands.isEmpty)
    }

    @Test func recordingReplacesDotsByBars() {
        let empty = RingDialModel.recording(levels: [])
        #expect(empty.dots.count == 60 && empty.bars.isEmpty && empty.hands.isEmpty)

        let half = RingDialModel.recording(levels: [Double](repeating: 0.5, count: 30))
        #expect(half.bars.count == 30)
        #expect(half.hands.map(\.position) == [0.5])
        // The hand takes the place of the next dot.
        #expect(half.dots.count == 29)

        let full = RingDialModel.recording(levels: [Double](repeating: 2, count: 70))
        #expect(full.bars.count == 60 && full.dots.isEmpty)
        #expect(full.bars.allSatisfy { $0.endInset <= 27.5 })
    }

    @Test func holdingGoesRoundOnceAMinute() {
        let now = RingDialModel.holding(elapsed: 42).arcs[0].end
        #expect(abs(now - 0.7) < 1e-9)
        #expect(abs(RingDialModel.holding(elapsed: 102).arcs[0].end - now) < 1e-9)
    }

    @Test func dateMarksTheHighestValueAndWrapsAtMidnight() {
        let model = RingDialModel.date(firstHour: 22, start: 23.5, values: [70, 118, 90])
        #expect(model.scale?.numerals == ["22", "23", "0", "1", "2", "3"])
        #expect(model.bars.map(\.position) == [0.25, 0.25 + 1.0 / 72, 0.25 + 2.0 / 72])
        #expect(model.bars.map { $0.color == Palette.partner } == [false, true, false])
        #expect(RingDialModel.date(firstHour: 18, start: 18, values: []).bars.isEmpty)
    }

    @Test func sleepPeriodsFollowEachOtherOnTheirOwnRings() {
        let model = RingDialModel.sleep(start: 13, periods: [.init(.core, minutes: 60), .init(.deep, minutes: 1)])
        #expect(model.arcs.count == 2)
        #expect(abs(model.arcs[0].start - (1.0 / 12 + 1.0 / 360)) < 1e-9)
        #expect(abs(model.arcs[0].end - (2.0 / 12 - 1.0 / 360)) < 1e-9)
        #expect(model.arcs[0].inset < model.arcs[1].inset)
        // A minute is only half a degree, and still has to be visible.
        #expect(model.arcs[1].end > model.arcs[1].start)
    }
}

struct WeekRangeTests {
    @Test func positionStaysOnTheLine() {
        #expect(WeekRange(low: 60, high: 80, current: 65).position == 0.25)
        #expect(WeekRange(low: 60, high: 80, current: 95).position == 1)
        #expect(WeekRange(low: 60, high: 80, current: 40).position == 0)
        #expect(WeekRange(low: 60, high: 60, current: 60).position == 0.5)
    }

    @Test func voiceOverReadsTheTimeInFull() {
        let labels = Demo.weekRows.map { $0.accessibilityLabel(now: Demo.now, calendar: Demo.partnerCalendar) }
        #expect(labels.prefix(4) == ["心率 72，3 分鐘前", "步數 6,120，12 分鐘前", "變異 48，2 小時前", "睡眠 7:12，今早"])
        #expect(labels.last == "呼吸 14.5，昨晚")
    }
}
