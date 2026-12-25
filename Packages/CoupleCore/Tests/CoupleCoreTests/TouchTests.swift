import Foundation
import Testing

@testable import CoupleCore

@Suite struct TouchPatternTests {
    @Test func normalisesTapTimes() throws {
        #expect(TouchPattern(taps: [5_000, 5_180, 5_900])?.offsets == [0, 180, 900])
        #expect(TouchPattern(taps: [900, 0, 180])?.offsets == [0, 180, 900])
        #expect(TouchPattern(taps: [-50])?.offsets == [0])
        #expect(TouchPattern.single.offsets == [0])
        #expect(TouchPattern(taps: []) == nil)
    }

    @Test func keepsEveryQuickTap() {
        // A fast double tap of a trembling finger is still two taps, just far enough apart to be felt.
        #expect(TouchPattern(taps: [0, 30])?.offsets == [0, 100])
        #expect(TouchPattern(taps: [0, 30, 60, 500])?.offsets == [0, 100, 200, 500])
        #expect(TouchPattern(taps: [7, 7, 7])?.offsets == [0, 100, 200])
    }

    @Test func cutsAtTheLimits() {
        #expect(TouchPattern(taps: (0..<40).map { $0 * 200 })?.offsets.count == 24)
        #expect(TouchPattern(taps: [0, 6_000, 6_001])?.offsets == [0, 6_000])
        #expect(TouchPattern(taps: [0, 5_950, 5_960])?.offsets == [0, 5_950])
        #expect(TouchPattern(taps: [.min, .max])?.offsets == [0])
        #expect(TouchPattern(taps: [.min, .min + 100])?.offsets == [0, 100])
    }

    @Test func alwaysWithinTheLimits() throws {
        var random = Randomness(seed: 1)
        for _ in 0..<300 {
            let taps = (0..<random.next(in: 1...60)).map { _ in Milliseconds(random.next(in: 0...9_000)) }
            let pattern = try #require(TouchPattern(taps: taps))
            #expect(pattern.offsets.first == 0)
            #expect(pattern.offsets.count <= TouchPattern.maximumTaps)
            #expect(pattern.length <= TouchPattern.maximumLength)
            #expect(pattern.gaps.dropFirst().allSatisfy { $0 >= TouchPattern.minimumGap })
            // Normalising twice changes nothing.
            #expect(TouchPattern(taps: pattern.offsets) == pattern)
        }
    }

    @Test func playback() throws {
        let pattern = try #require(TouchPattern(taps: [0, 180, 900]))
        #expect(pattern.length == 900)
        #expect(pattern.gaps == [0, 180, 720])
        #expect(pattern.playbackOffsets() == [.zero, .milliseconds(180), .milliseconds(900)])
        #expect(pattern.playbackOffsets(after: .seconds(1)).first == .seconds(1))
    }

    @Test func aStrangePatternFromTheNetworkBecomesPlayable() throws {
        let pattern = try JSONDecoder().decode(TouchPattern.self, from: Data("[0,1,2,99999]".utf8))
        #expect(pattern.offsets == [0, 100, 200])
        #expect(throws: (any Error).self) { try JSONDecoder().decode(TouchPattern.self, from: Data("[]".utf8)) }
    }

    @Test func recorder() {
        var recorder = TouchRecorder()
        #expect(recorder.pattern == nil)
        #expect(!recorder.isFull(at: 0))
        recorder.tap(at: 10_000)
        recorder.tap(at: 10_300)
        #expect(recorder.count == 2)
        #expect(recorder.pattern?.offsets == [0, 300])
        #expect(!recorder.isFull(at: 16_000))
        #expect(recorder.isFull(at: 16_001))
        let isTaken = recorder.tap(at: 16_001)
        #expect(!isTaken)
        #expect(recorder.count == 2)
        recorder.reset()
        #expect(recorder.pattern == nil)
    }

    @Test func recorderCountsWhatFits() {
        var recorder = TouchRecorder()
        let taken = (0..<100).filter { recorder.tap(at: Milliseconds($0) * 20) }.count
        #expect(taken == 24)
        #expect(recorder.pattern?.offsets.count == 24)
    }
}

@Suite struct BeatSchedulerTests {
    /// Mutating methods cannot be called inside of `#expect`.
    private func expectBeat(
        _ isDue: Bool, _ scheduler: inout BeatScheduler, at time: Milliseconds,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let isTaken = scheduler.takeBeat(at: time)
        #expect(isTaken == isDue, sourceLocation: sourceLocation)
    }

    /// Plays until `end` and returns the times of the beats.
    private func beats(
        _ scheduler: inout BeatScheduler, until end: Milliseconds, delay: Milliseconds = 0
    ) -> [Milliseconds] {
        var result: [Milliseconds] = []
        while let beat = scheduler.nextBeat, beat < end {
            if scheduler.takeBeat(at: beat + delay) { result.append(beat) }
        }
        return result
    }

    private func expectBeats(
        _ expected: [Milliseconds], _ scheduler: inout BeatScheduler, until end: Milliseconds,
        delay: Milliseconds = 0, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let result = beats(&scheduler, until: end, delay: delay)
        #expect(result == expected, sourceLocation: sourceLocation)
    }

    @Test func steadyRate() {
        var scheduler = BeatScheduler()
        scheduler.setRate(60, at: 0)
        #expect(scheduler.nextBeat == nil)
        scheduler.press(at: 5_000)
        expectBeats([5_000, 6_000, 7_000, 8_000], &scheduler, until: 9_000)
        scheduler.release()
        #expect(scheduler.nextBeat == nil)
        expectBeat(false, &scheduler, at: 9_000)
    }

    @Test func roundingDoesNotAddUp() {
        var scheduler = BeatScheduler()
        scheduler.setRate(72, at: 0)
        scheduler.press(at: 0)
        let count = beats(&scheduler, until: 600_000).count
        #expect(count == 720)
    }

    @Test func aNewRateKeepsTheProgressOfTheBeat() {
        var scheduler = BeatScheduler()
        scheduler.setRate(60, at: 0)
        scheduler.press(at: 0)
        expectBeat(true, &scheduler, at: 0)
        // Half of the beat has passed. The other half takes 250 ms at the double rate.
        scheduler.setRate(120, at: 500)
        expectBeats([750, 1_250], &scheduler, until: 1_500)
        // Many small changes do not move the next beat by themselves.
        for time in 1_250..<1_600 { scheduler.setRate(120, at: Milliseconds(time)) }
        #expect(scheduler.nextBeat == 1_750)
    }

    @Test func aChangeNeverCausesASkipOrABurst() {
        var random = Randomness(seed: 2)
        var scheduler = BeatScheduler()
        scheduler.press(at: 0)
        var last: Milliseconds?
        for second in 0..<600 {
            let time = Milliseconds(second) * 1_000
            scheduler.setRate(Double(random.next(in: 30...220)), at: time)
            for beat in beats(&scheduler, until: time + 1_000) {
                if let last {
                    #expect(beat - last >= BeatScheduler.minimumGap)
                    #expect(beat - last <= 2_000)
                }
                last = beat
            }
        }
    }

    @Test func rateArrivesAfterThePress() {
        var scheduler = BeatScheduler()
        scheduler.press(at: 0)
        #expect(scheduler.nextBeat == nil)
        scheduler.setRate(60, at: 700)
        #expect(scheduler.nextBeat == 700)
    }

    @Test func absurdRates() {
        var scheduler = BeatScheduler()
        for rate in [0, -5, Double.nan, .infinity] { scheduler.setRate(rate, at: 0) }
        #expect(scheduler.beatsPerMinute == nil)
        scheduler.setRate(4_000, at: 0)
        #expect(scheduler.beatsPerMinute.map { Int($0.rounded()) } == 220)
        scheduler.setRate(1, at: 0)
        #expect(scheduler.beatsPerMinute.map { Int($0.rounded()) } == 30)
        scheduler.setRate(0, at: 0)
        #expect(scheduler.beatsPerMinute.map { Int($0.rounded()) } == 30)
    }

    @Test func pressingAgainAtOnceKeepsTheGap() {
        var scheduler = BeatScheduler()
        scheduler.setRate(60, at: 0)
        scheduler.press(at: 0)
        expectBeat(true, &scheduler, at: 0)
        scheduler.release()
        scheduler.press(at: 20)
        #expect(scheduler.nextBeat == 100)
        // Pressing while pressed does not restart the rhythm.
        expectBeat(true, &scheduler, at: 100)
        scheduler.press(at: 200)
        #expect(scheduler.nextBeat == 1_100)
    }

    @Test func aSmallDelayKeepsTheRhythm() {
        var scheduler = BeatScheduler()
        scheduler.setRate(60, at: 0)
        scheduler.press(at: 0)
        expectBeats([0, 1_000, 2_000, 3_000], &scheduler, until: 4_000, delay: 60)
        expectBeat(false, &scheduler, at: 3_999)
    }

    @Test func aLongDelayDoesNotCauseABurst() {
        var scheduler = BeatScheduler()
        scheduler.setRate(60, at: 0)
        scheduler.press(at: 0)
        expectBeat(true, &scheduler, at: 0)
        expectBeat(true, &scheduler, at: 30_700)
        expectBeat(false, &scheduler, at: 30_701)
        #expect(scheduler.nextBeat == 31_700)
    }

    @Test func clip() throws {
        let clip = try #require(BeatClip(rates: [60, 60, 120]))
        #expect(clip.length == 3_000)
        #expect(clip.beats == [0, 1_000, 2_000, 2_500])
        let fine = try #require(BeatClip(rates: [Int](repeating: 72, count: 300), step: 100))
        #expect(fine.beats.count == 36)
        #expect(zip(fine.beats.dropFirst(), fine.beats).allSatisfy { [833, 834].contains($0 - $1) })
    }

    @Test func clipLimits() {
        #expect(BeatClip(rates: []) == nil)
        #expect(BeatClip(rates: [60], step: 99) == nil)
        #expect(BeatClip(rates: [60], step: 30_001) == nil)
        #expect(BeatClip(rates: [Int](repeating: 60, count: 99))?.length == 30_000)
        #expect(BeatClip(rates: [0, 999])?.rates == [30, 220])
    }
}

@Suite struct HeartFeedTests {
    @Test func fromWaitingToLiveToReconnecting() {
        var feed = HeartFeed()
        #expect(feed.state(at: 0) == .waiting)
        #expect(feed.nextChange(after: 0) == nil)
        feed.receive(bpm: 72, at: 1_000)
        #expect(feed.state(at: 1_000) == .live(bpm: 72, age: 0))
        #expect(feed.state(at: 15_999) == .live(bpm: 72, age: 14_999))
        #expect(feed.nextChange(after: 5_000) == 16_000)
        #expect(feed.state(at: 16_000) == .reconnecting(lastBpm: 72, age: 15_000))
        #expect(feed.nextChange(after: 16_000) == nil)
        feed.receive(bpm: 75, at: 20_000)
        #expect(feed.state(at: 20_500) == .live(bpm: 75, age: 500))
    }

    @Test func aValueThatWasLongOnTheWayIsNotLive() {
        var feed = HeartFeed()
        feed.receive(bpm: 90, at: 1_000)
        #expect(feed.state(at: 60_000) == .reconnecting(lastBpm: 90, age: 59_000))
    }

    @Test func olderValuesAreIgnored() {
        var feed = HeartFeed()
        feed.receive(bpm: 80, at: 5_000)
        feed.receive(bpm: 60, at: 4_000)
        #expect(feed.state(at: 5_000) == .live(bpm: 80, age: 0))
        feed.receive(bpm: 0, at: 6_000)
        #expect(feed.state(at: 6_000) == .live(bpm: 80, age: 1_000))
    }

    @Test func aSenderWithAClockAheadIsNotFresherThanNow() {
        var feed = HeartFeed()
        feed.receive(bpm: 80, at: 9_000)
        #expect(feed.state(at: 5_000) == .live(bpm: 80, age: 0))
    }

    @Test func theEndIsFinal() {
        var feed = HeartFeed()
        feed.receive(bpm: 80, at: 0)
        feed.end()
        feed.receive(bpm: 81, at: 1_000)
        #expect(feed.state(at: 1_000) == .ended)
        #expect(feed.nextChange(after: 1_000) == nil)
    }
}
