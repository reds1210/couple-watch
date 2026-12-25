import Foundation
import Testing

@testable import CoupleCore

private func point(_ latitude: Double, _ longitude: Double) throws -> GeoPoint {
    try #require(GeoPoint(latitude: latitude, longitude: longitude))
}

private func isClose(_ left: Double, _ right: Double, within tolerance: Double = 0.01) -> Bool {
    abs(left - right) <= tolerance
}

@Suite struct GeoTests {
    @Test func validPoints() {
        #expect(GeoPoint(latitude: 90, longitude: -180) != nil)
        for (latitude, longitude) in [(90.1, 0.0), (0, 180.1), (.nan, 0), (0, .infinity)] {
            #expect(GeoPoint(latitude: latitude, longitude: longitude) == nil)
        }
        #expect(SharedLocation(latitude: 91, longitude: 0, accuracy: 5, at: 0).point == nil)
    }

    @Test func distances() throws {
        let origin = try point(0, 0)
        #expect(Geo.distance(from: origin, to: origin) == 0)
        // One degree of a great circle.
        #expect(isClose(Geo.distance(from: origin, to: try point(0, 1)), 111_195.08))
        #expect(isClose(Geo.distance(from: origin, to: try point(1, 0)), 111_195.08))
        #expect(isClose(Geo.distance(from: try point(0, 179.5), to: try point(0, -179.5)), 111_195.08))
        #expect(isClose(Geo.distance(from: origin, to: try point(0, 180)), 20_015_114.35, within: 1))
        #expect(isClose(Geo.distance(from: try point(90, 0), to: try point(-90, 77)), 20_015_114.35, within: 1))
        // Meridians are half as far apart at 60 degrees.
        #expect(isClose(Geo.distance(from: try point(60, 0), to: try point(60, 0.001)), 55.6, within: 0.01))
        let (a, b) = (try point(12.5, 40), try point(-3, 100.25))
        #expect(isClose(Geo.distance(from: a, to: b), Geo.distance(from: b, to: a), within: 0.000_1))
    }

    @Test func bearings() throws {
        let origin = try point(0, 0)
        #expect(Geo.bearing(from: origin, to: try point(1, 0)) == 0)
        #expect(isClose(Geo.bearing(from: origin, to: try point(0, 1)), 90))
        #expect(isClose(Geo.bearing(from: origin, to: try point(-1, 0)), 180))
        #expect(isClose(Geo.bearing(from: origin, to: try point(0, -1)), 270))
        #expect(isClose(Geo.bearing(from: try point(0, 179.5), to: try point(0, -179.5)), 90))
        #expect(isClose(Geo.bearing(from: origin, to: try point(0.001, 0.001)), 45))
        #expect((0..<360).contains(Geo.bearing(from: origin, to: origin)))
        #expect((0..<360).contains(Geo.bearing(from: origin, to: try point(10, -0.000_000_000_000_1))))
    }

    @Test func arrow() {
        #expect(Geo.arrowAngle(bearing: 90, heading: 0) == 90)
        #expect(Geo.arrowAngle(bearing: 10, heading: 350) == 20)
        #expect(Geo.arrowAngle(bearing: 350, heading: 10) == -20)
        #expect(Geo.arrowAngle(bearing: 180, heading: 0) == -180)
        #expect(Geo.arrowAngle(bearing: 0, heading: 720) == 0)
        #expect(Geo.arrowAngle(bearing: .nan, heading: 0) == 0)
    }

    @Test func theArrowTurnsTheShortWay() {
        #expect(Geo.shortestTurn(from: 350, to: 10) == 370)
        #expect(Geo.shortestTurn(from: 10, to: 350) == -10)
        #expect(Geo.shortestTurn(from: 730, to: 20) == 740)
        #expect(Geo.shortestTurn(from: -10, to: 350) == -10)
    }

    @Test(arguments: [
        (5, 0, RoundedDistance.within(meters: 50)), (30, 40, .within(meters: 50)), (30, 60, .within(meters: 100)),
        (2_000, 3_000, .within(meters: 5_000)), (-1, 0, .within(meters: 50)), (.nan, .nan, .within(meters: 50)),
        (0, .infinity, .within(meters: 50)), (0, 1e12, .within(meters: 20_000_000)),
        (84, 0, .meters(80)), (85, 0, .meters(90)), (84, 60, .meters(80)), (994, 0, .meters(990)),
        (995, 0, .kilometers(1)), (1_049, 0, .kilometers(1)), (1_051, 0, .kilometers(1.1)),
        (9_949, 0, .kilometers(9.9)), (9_951, 0, .kilometers(10)), (12_400, 0, .kilometers(12)),
    ] as [(Double, Double, RoundedDistance)])
    func rounding(_ meters: Double, _ uncertainty: Double, _ expected: RoundedDistance) {
        #expect(RoundedDistance(meters, uncertainty: uncertainty) == expected)
    }
}

@Suite struct FreshnessTests {
    @Test(arguments: [
        (-5_000, Freshness.justNow), (0, .justNow), (59_999, .justNow), (60_000, .minutes(1)),
        (3_599_999, .minutes(59)), (3_600_000, .hours(1)), (86_399_999, .hours(23)), (86_400_000, .days(1)),
        (400 * 86_400_000, .days(400)),
    ] as [(Milliseconds, Freshness)])
    func steps(_ age: Milliseconds, _ expected: Freshness) {
        #expect(Freshness(age: age) == expected)
        #expect(Freshness(of: 1_000_000, at: Timestamp(1_000_000) + age) == expected)
    }

    @Test func nextChangeIsWhereTheTextChanges() {
        let time: Timestamp = 5_000
        var now = time
        for _ in 0..<100 {
            let next = Freshness.nextChange(of: time, after: now)
            #expect(next > now)
            #expect(Freshness(of: time, at: next - 1) == Freshness(of: time, at: now))
            #expect(Freshness(of: time, at: next) != Freshness(of: time, at: now))
            now = next
        }
        // 60 minutes, 23 hours, then days.
        #expect(Freshness(of: time, at: now) == .days(100 - 59 - 23))
        #expect(Freshness.nextChange(of: 9_000, after: 1_000) == 69_000)
    }
}

@Suite struct ServerClockTests {
    @Test func unknownAtFirst() {
        let clock = ServerClock()
        #expect(!clock.isKnown)
        #expect(clock.offset == 0)
        #expect(clock.uncertainty == nil)
        #expect(clock.serverTime(at: 500) == 500)
        #expect(clock.latestServerTime(at: 500) == 500)
    }

    @Test func halfTheRoundTripIsAssumedForEachWay() {
        var clock = ServerClock()
        clock.record(sent: 0, received: 100, serverTime: 1_050)
        #expect(clock.isKnown)
        #expect(clock.offset == 1_000)
        #expect(clock.uncertainty == 50)
        #expect(clock.serverTime(at: 5_000) == 6_000)
        #expect(clock.deviceTime(at: 6_000) == 5_000)
        // At most 50 ms more, and one more for every ten seconds since the measurement.
        #expect(clock.latestServerTime(at: 100) == 1_150)
        #expect(clock.latestServerTime(at: 100_100) == 101_160)
    }

    @Test func aQuickAnswerWins() {
        var clock = ServerClock()
        // A long poll: the server answered at the very end of 25 seconds.
        clock.record(sent: 0, received: 25_000, serverTime: 26_000)
        #expect(clock.offset == 13_500)
        clock.record(sent: 25_000, received: 25_080, serverTime: 26_040)
        #expect(clock.offset == 1_000)
        // Slower answers do not make it worse again.
        clock.record(sent: 26_000, received: 27_000, serverTime: 27_900)
        clock.record(sent: 27_000, received: 52_000, serverTime: 53_000)
        #expect(clock.offset == 1_000)
        #expect(clock.uncertainty == 40)
        // A quicker one replaces it.
        clock.record(sent: 52_000, received: 52_040, serverTime: 53_030)
        #expect(clock.offset == 1_010)
    }

    @Test func aChangedDeviceClockIsNoticed() {
        var clock = ServerClock()
        clock.record(sent: 0, received: 40, serverTime: 1_020)
        // The device clock was set forward by an hour, and the next answer is slow.
        clock.record(sent: 3_600_000, received: 3_602_000, serverTime: 2_000)
        #expect(clock.offset == 2_000 - 3_601_000)
        // A change in the middle of a request cannot be measured.
        clock.record(sent: 3_700_000, received: 100_000, serverTime: 102_000)
        #expect(clock.offset == 2_000 - 3_601_000)
    }

    @Test func oldValuesLoseTheirWeight() {
        var clock = ServerClock()
        clock.record(sent: 0, received: 20, serverTime: 10)
        // After ten hours the clocks may have drifted apart by more than this answer is uncertain.
        clock.record(sent: 36_000_000, received: 36_001_000, serverTime: 36_002_000)
        #expect(clock.offset == 1_500)
    }
}

@Suite struct BreathPlanTests {
    @Test func phases() throws {
        let plan = try #require(BreathPlan(start: 100_000, pattern: [4_000, 2_000, 6_000]))
        #expect(plan.length == 12_000)
        func moment(_ time: Milliseconds) -> BreathPlan.Moment { plan.moment(at: Timestamp(100_000 + time)) }

        #expect(moment(-3_000) == .init(phase: .countdown, progress: 0, remaining: 3_000, breaths: 0, fullness: 0))
        #expect(moment(0) == .init(phase: .inhale, progress: 0, remaining: 4_000, breaths: 0, fullness: 0))
        #expect(moment(1_000) == .init(phase: .inhale, progress: 0.25, remaining: 3_000, breaths: 0, fullness: 0.25))
        #expect(moment(4_000) == .init(phase: .holdFull, progress: 0, remaining: 2_000, breaths: 0, fullness: 1))
        #expect(moment(6_000) == .init(phase: .exhale, progress: 0, remaining: 6_000, breaths: 0, fullness: 1))
        #expect(moment(9_000) == .init(phase: .exhale, progress: 0.5, remaining: 3_000, breaths: 0, fullness: 0.5))
        #expect(moment(12_000) == .init(phase: .inhale, progress: 0, remaining: 4_000, breaths: 1, fullness: 0))
        #expect(moment(5 * 12_000 + 5_000).breaths == 5)
    }

    @Test func fourPhasesAndSkippedPhases() throws {
        let box = try #require(BreathPlan(start: 0, pattern: [4_000, 4_000, 4_000, 4_000]))
        #expect(box.moment(at: 13_000).phase == .holdEmpty)
        #expect(box.moment(at: 13_000).fullness == 0)
        let direct = try #require(BreathPlan(start: 0, pattern: [4_000, 0, 6_000]))
        #expect(direct.moment(at: 3_999).phase == .inhale)
        #expect(direct.moment(at: 4_000).phase == .exhale)
    }

    @Test(arguments: [
        [], [4_000], [4_000, 6_000], [0, 0, 0], [4_000, 1_000, 0], [500, 0, 4_000], [4_000, -1, 4_000],
        [4_000, 0, 30_001], [4_000, 0, 4_000, 0, 1],
    ] as [[Milliseconds]])
    func impossiblePatterns(_ pattern: [Milliseconds]) {
        #expect(BreathPlan(start: 0, pattern: pattern) == nil)
    }

    @Test func twoDevicesWithDifferentClocksBreatheTogether() throws {
        let plan = try #require(BreathPlan(start: 1_000_000, pattern: [4_000, 2_000, 6_000]))
        // One clock is 90 seconds ahead of the server and the other one 7 seconds behind.
        var ahead = ServerClock()
        ahead.record(sent: 1_090_000, received: 1_090_060, serverTime: 1_000_030)
        var behind = ServerClock()
        behind.record(sent: 993_000, received: 993_100, serverTime: 1_000_050)
        let first = plan.moment(at: ahead.serverTime(at: 1_090_000 + 7_500))
        let second = plan.moment(at: behind.serverTime(at: 993_000 + 7_500))
        #expect(first == second)
        #expect(first.phase == .exhale)
    }
}

@Suite struct DialGeometryTests {
    private func time(_ text: String) throws -> TimeOfDay { try #require(TimeOfDay(text)) }

    @Test func angles() throws {
        for (text, long, short) in [
            ("00:00", 0.0, 0.0), ("06:00", 90, 180), ("12:00", 180, 0), ("18:00", 270, 180), ("03:00", 45, 90),
            ("23:59", 359.75, 359.5), ("12:01", 180.25, 0.5),
        ] {
            #expect(DialGeometry.angle(of: try time(text), on: .twentyFourHours) == long, "\(text)")
            #expect(DialGeometry.angle(of: try time(text), on: .twelveHours) == short, "\(text)")
        }
    }

    @Test func angleOfAFraction() {
        #expect(DialGeometry.angle(ofFraction: 0) == 0)
        #expect(DialGeometry.angle(ofFraction: 0.25) == 90)
        #expect(DialGeometry.angle(ofFraction: 1) == 360)
        #expect(DialGeometry.angle(ofFraction: 1.5) == 540)
        #expect(DialGeometry.angle(ofFraction: .nan) == 0)
    }

    @Test func arcs() throws {
        let night = DialGeometry.arc(from: try time("23:00"), to: try time("07:30"), on: .twentyFourHours)
        #expect(night == .init(start: 345, sweep: 127.5))
        #expect(night.end == 472.5)
        let day = DialGeometry.arc(from: try time("09:00"), to: try time("18:00"), on: .twentyFourHours)
        #expect(day == .init(start: 135, sweep: 135))
        let half = DialGeometry.arc(from: try time("11:00"), to: try time("13:00"), on: .twelveHours)
        #expect(half == .init(start: 330, sweep: 60))
        // Nine hours fit on a 12-hour face, fifteen do not.
        #expect(DialGeometry.arc(from: try time("22:00"), to: try time("07:00"), on: .twelveHours).sweep == 270)
        #expect(DialGeometry.arc(from: try time("09:00"), to: try time("00:00"), on: .twelveHours).sweep == 360)
        #expect(DialGeometry.arc(from: try time("09:00"), to: try time("09:00"), on: .twentyFourHours).sweep == 0)
        #expect(DialGeometry.arc(from: try time("00:00"), to: try time("23:59"), on: .twentyFourHours).sweep == 359.75)
    }

    @Test func barHeights() throws {
        #expect(DialGeometry.barHeights(of: [0, 50, 200, -5]) == [0, 0.25, 1, 0])
        #expect(DialGeometry.barHeights(of: [0, 0]) == [0, 0])
        #expect(DialGeometry.barHeights(of: []) == [])
        let hours = HourlySteps(day: try #require(CalendarDay("2026-12-26")), steps: [0, 10, 20], at: 0)
        #expect(hours.barHeights.count == 24)
        #expect(hours.barHeights.prefix(4) == [0, 0.5, 1, 0])
    }

    @Test func positionInTheRangeOfTheLastDays() {
        #expect(DialGeometry.position(of: 60, among: [50, 70, 55]) == 0.5)
        #expect(DialGeometry.position(of: 50, among: [50, 70]) == 0)
        #expect(DialGeometry.position(of: 90, among: [50, 70]) == 1)
        #expect(DialGeometry.position(of: 10, among: [50, 70]) == 0)
        #expect(DialGeometry.position(of: 60, among: [60]) == nil)
        #expect(DialGeometry.position(of: 60, among: []) == nil)
        #expect(DialGeometry.position(of: .nan, among: [50, 70]) == nil)
        #expect(DialGeometry.position(of: 60, among: [50, .nan]) == nil)
        // Without any difference between the days there is no scale, but above and below still mean something.
        #expect(DialGeometry.position(of: 60, among: [60, 60]) == 0.5)
        #expect(DialGeometry.position(of: 61, among: [60, 60]) == 1)
        #expect(DialGeometry.position(of: 59, among: [60, 60]) == 0)
    }
}
