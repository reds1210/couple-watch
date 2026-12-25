import SwiftUI

extension RingDialModel {
    /// Touches on a ring of six seconds. The first tap is at the top and starts the clock.
    /// - Parameters:
    ///   - taps: Seconds since the first tap.
    ///   - elapsed: Seconds since the first tap, or `nil` before it.
    public static func rhythm(taps: [TimeInterval], elapsed: TimeInterval?, length: TimeInterval = 6) -> RingDialModel {
        let numerals = (0..<Int(length)).map(String.init)
        var model = RingDialModel(scale: DialScale(tickCount: 60, numerals: numerals))
        guard let elapsed else { return model }
        let now = min(max(elapsed / length, 0), 1)
        model.arcs = [Arc(from: 0, to: now, inset: 17, width: 1.8, color: Palette.mist)]
        model.dots = taps.map { Dot(at: $0 / length, inset: 17, radius: 5.4, color: Palette.cream) }
        model.hands = [Hand(at: now, from: 27.8, to: -1.8, width: 2.7, color: Palette.cream, gap: 1.35)]
        return model
    }

    /// A voice recording: one bar for every interval that is recorded, one dot for every interval that is left.
    /// - Parameters:
    ///   - levels: Loudness of each interval so far, from 0 to 1.
    ///   - capacity: Number of intervals on a full turn; 60 with half a second each make 30 seconds.
    public static func recording(levels: [Double], capacity: Int = 60) -> RingDialModel {
        let recorded = levels.prefix(capacity)
        let step = 1 / Double(max(capacity, 1))
        let bars = recorded.enumerated().map { index, level in
            Bar(
                at: Double(index) * step, from: 3.4, to: 7.9 + 19.2 * CGFloat(min(max(level, 0), 1)),
                width: 3.95, color: Palette.cream
            )
        }
        let firstFree = recorded.isEmpty ? 0 : recorded.count + 1
        let dots = (min(firstFree, capacity)..<capacity).map {
            Dot(at: Double($0) * step, inset: 5.6, radius: 1.7, color: Palette.mist)
        }
        let hand = Hand(at: Double(recorded.count) * step, from: 38.4, to: -1.1, width: 3.4, color: Palette.cream)
        return RingDialModel(bars: bars, dots: dots, hands: recorded.isEmpty ? [] : [hand])
    }

    /// Both people hold their watch: two hands go round together once a minute.
    public static func holding(elapsed: TimeInterval) -> RingDialModel {
        let now = elapsed.truncatingRemainder(dividingBy: 60) / 60
        let start = 4.0 / 360
        let offset = 2.6 / 360
        return RingDialModel(
            scale: DialScale(tickCount: 60, majorEvery: 5),
            arcs: [
                Arc(from: start, to: now, inset: 15.3, width: 3.6, color: Palette.partner),
                Arc(from: start, to: now, inset: 21.5, width: 3.6, color: Palette.cream),
            ],
            hands: [
                Hand(at: now - offset, from: 47.6, to: 5.4, width: 5, color: Palette.partner),
                Hand(at: now + offset, from: 47.6, to: 5.4, width: 5, color: Palette.cream),
            ]
        )
    }

    /// Heart rate during a date on a ring of six hours. The highest value is red.
    /// - Parameters:
    ///   - firstHour: Hour at the top of the ring, for example 18.
    ///   - start: Hour of the first value, for example 19.55 for 19:33.
    ///   - values: One value for every five minutes.
    public static func date(firstHour: Int, start: Double, values: [Double]) -> RingDialModel {
        let numerals = (0..<6).map { String((firstHour + $0) % 24) }
        let lowest = values.min() ?? 0
        let highest = values.max() ?? 0
        let peak = values.firstIndex(of: highest)
        let bars = values.enumerated().map { index, value in
            let level = highest > lowest ? (value - lowest) / (highest - lowest) : 0.5
            return Bar(
                at: (start - Double(firstHour)) / 6 + Double(index) / 72,
                from: 27.8, to: 22.9 - 13.1 * CGFloat(level),
                width: 3.1, color: index == peak ? Palette.partner : Palette.cream
            )
        }
        return RingDialModel(scale: DialScale(tickCount: 72, numerals: numerals), bars: bars)
    }

    /// A period of one sleep stage.
    public struct SleepPeriod: Sendable, Equatable {
        public var stage: SleepStage
        public var minutes: Double

        public init(_ stage: SleepStage, minutes: Double) {
            self.stage = stage
            self.minutes = minutes
        }
    }

    /// One night on an ordinary clock face of twelve hours. Each stage has its own ring.
    /// - Parameter start: Hour at which the first period begins, in the partner's local time.
    public static func sleep(start: Double, periods: [SleepPeriod]) -> RingDialModel {
        var arcs: [Arc] = []
        var position = start.truncatingRemainder(dividingBy: 12) / 12
        for period in periods {
            let length = period.minutes / 720
            // A small gap makes a change of stage visible, but a very short period must not disappear.
            let gap = min(1.0 / 360, length / 4)
            arcs.append(
                Arc(
                    from: position + gap, to: position + length - gap,
                    inset: inset(of: period.stage), width: 6.5, color: period.stage.color, isRounded: false
                )
            )
            position += length
        }
        return RingDialModel(scale: DialScale(tickCount: 60, majorEvery: 5, numerals: ["12", "3", "6", "9"]), arcs: arcs)
    }

    private static func inset(of stage: SleepStage) -> CGFloat {
        switch stage {
        case .awake: 10
        case .rem: 18
        case .core: 26
        case .deep: 34
        }
    }
}
