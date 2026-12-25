import Foundation
import Testing
@testable import CoupleKit

struct SampleGapMeterTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test func measuresGapsBetweenSamplesButNotTheFirstDelay() {
        var meter = SampleGapMeter(start: start)
        #expect(meter.sampleArrived(at: at(9)) == 9)
        meter.sampleArrived(at: at(14))
        #expect(meter.sampleArrived(at: at(21)) == 7)
        #expect(meter.count == 3)
        #expect(meter.firstSampleDelay == 9)
        #expect(meter.longestGap == 7)
    }

    @Test func waitsLongerForTheFirstSample() {
        var meter = SampleGapMeter(start: start)
        #expect(!meter.isStalled(at: at(29)))
        #expect(meter.isStalled(at: at(30)))
        meter.sampleArrived(at: at(30))
        #expect(!meter.isStalled(at: at(44)))
        #expect(meter.isStalled(at: at(45)))
    }

    @Test func countsRestartsAndKeepsTheGapAcrossThem() {
        var meter = SampleGapMeter(start: start)
        meter.sampleArrived(at: at(5))
        meter.sessionRestarted(at: at(20))
        #expect(!meter.isStalled(at: at(49)))
        meter.sampleArrived(at: at(28))
        #expect(meter.restarts == 1)
        #expect(meter.longestGap == 23)
    }

    @Test func doesNotStallRightAfterHaptics() {
        var meter = SampleGapMeter(start: start)
        meter.sampleArrived(at: at(5))
        meter.waitAgain(from: at(60))
        #expect(!meter.isStalled(at: at(74)))
        #expect(meter.isStalled(at: at(75)))
        #expect(meter.silence(at: at(60)) == 55)
    }
}
