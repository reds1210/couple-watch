import CoreGraphics
import Foundation
import Testing
@testable import CoupleUI

struct DialGeometryTests {
    /// The dial of a 42 mm watch, where one unit is one point.
    private let dial = DialGeometry(center: CGPoint(x: 93.5, y: 117), radius: 79)

    @Test(arguments: [(0.0, 0.0), (6, 90), (12, 180), (18, 270), (23.15, 347.25), (24, 360)])
    func hoursRunClockwiseFromTheTop(hour: Double, degrees: Double) {
        #expect(abs(DialGeometry.angle(ofHour: hour).degrees - degrees) < 1e-9)
    }

    @Test func quarterDayPointsLieOnTheAxes() {
        expect(dial.point(at: DialGeometry.angle(ofHour: 0), inset: 0), isAt: 93.5, 38)
        expect(dial.point(at: DialGeometry.angle(ofHour: 6), inset: 0), isAt: 172.5, 117)
        expect(dial.point(at: DialGeometry.angle(ofHour: 12), inset: 0), isAt: 93.5, 196)
        expect(dial.point(at: DialGeometry.angle(ofHour: 18), inset: 0), isAt: 14.5, 117)
    }

    @Test func insetsPointToTheCentreAndGrowWithTheDial() {
        // The numbers of the dial are 4.5 units inside the ticks.
        expect(dial.point(at: DialGeometry.angle(ofHour: 6), inset: 4.5), isAt: 168, 117)
        let large = DialGeometry(center: .zero, radius: 158)
        #expect(large.unit == 2)
        #expect(large.distance(inset: 29) == 100)
        // A negative inset is outside the ticks, like the end of the partner's hand.
        #expect(large.distance(inset: -2) == 162)
    }

    @Test(arguments: [79.0, 88, 150, 188])
    func aViewOfTheRightSizeGivesTheRequestedRadius(radius: Double) {
        let side = DialGeometry.side(forRadius: radius)
        let fitted = DialGeometry(fitting: CGSize(width: side, height: side + 40))
        #expect(abs(Double(fitted.radius) - radius) < 1e-4)
        expect(fitted.center, isAt: side / 2, side / 2 + 20)
        // The hand ends 2 units outside the ticks, and its round end needs another 1.5.
        #expect(fitted.distance(inset: -3.5) <= side / 2 + 1e-4)
    }

    private func expect(
        _ point: CGPoint, isAt x: CGFloat, _ y: CGFloat, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(abs(point.x - x) < 1e-3 && abs(point.y - y) < 1e-3, "\(point)", sourceLocation: sourceLocation)
    }
}

struct DialScaleTests {
    @Test func dayLeavesFiveDegreesFreeAroundTheNumbers() {
        let ticks = DialScale.day.ticks
        // 24 hours without 0, 6, 12 and 18; 72 quarters without the two next to each of these numbers.
        #expect(ticks.major.count == 20)
        #expect(ticks.minor.count == 64)
        for tick in ticks.major + ticks.minor {
            let pastNumber = tick.degrees.truncatingRemainder(dividingBy: 90)
            #expect(min(pastNumber, 90 - pastNumber) > 5)
        }
        #expect(ticks.minor.contains { abs($0.degrees - 7.5) < 1e-9 })
    }

    @Test func onlyTheTickUnderANumberIsLeftOutWhenTicksAreFurtherApart() {
        #expect(RingDialModel.rhythm(taps: [], elapsed: nil).scale?.ticks.minor.count == 54)
        #expect(RingDialModel.sleep(start: 0, periods: []).scale?.ticks.major.count == 8)
    }

    @Test func aScaleWithoutNumbersKeepsEveryTick() {
        let ticks = DialScale(tickCount: 60, majorEvery: 5).ticks
        #expect(ticks.major.count == 12)
        #expect(ticks.minor.count == 48)
        #expect(DialScale(tickCount: 0).ticks.minor.isEmpty)
    }
}
