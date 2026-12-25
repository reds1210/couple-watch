import Foundation

/// Turns a changing heart rate into single beats, for haptics and animation.
///
/// ```swift
/// scheduler.press(at: now())
/// while let beat = scheduler.nextBeat {
///     try await sleep(until: beat)            // start over when the rate changes meanwhile
///     if scheduler.takeBeat(at: now()) { play() }
/// }
/// ```
///
/// A new rate changes the speed from now on, but not the progress within the current beat. The rhythm therefore
/// never jumps. All times are milliseconds from any clock that does not jump, for example the uptime.
public struct BeatScheduler: Sendable, Hashable {
    /// Rates outside this range are moved to its edge.
    public static let rateRange: ClosedRange<Double> = 30...220
    /// The shortest time between two beats that the watch can play.
    public static let minimumGap: Milliseconds = 100

    /// True between `press(at:)` and `release()`.
    public private(set) var isPressed = false
    /// Milliseconds per beat. nil until the first rate is known.
    private var interval: Double?
    /// The progress within the current beat, 0...1, at the time `anchor`. A beat is due when it reaches 1.
    private var progress = 1.0
    private var anchor = 0.0
    private var lastBeat: Double?

    public init() {}

    /// The rate in use, after limiting it to `rateRange`.
    public var beatsPerMinute: Double? { interval.map { 60_000 / $0 } }

    /// Takes over a new heart rate. Zero, negative and undefined values are ignored.
    public mutating func setRate(_ beatsPerMinute: Double, at time: Milliseconds) {
        guard beatsPerMinute.isFinite, beatsPerMinute > 0 else { return }
        let rate = min(max(beatsPerMinute, Self.rateRange.lowerBound), Self.rateRange.upperBound)
        if let interval {
            let reached = progress + max(0, Double(time) - anchor) / interval
            // A beat that is due but was not taken yet keeps its time.
            if reached < 1 {
                progress = reached
                anchor = max(anchor, Double(time))
            } else {
                anchor += (1 - progress) * interval
                progress = 1
            }
        } else {
            anchor = Double(time)
        }
        interval = 60_000 / rate
    }

    /// Starts playing. The first beat is due at once, so the finger feels an answer immediately.
    public mutating func press(at time: Milliseconds) {
        guard !isPressed else { return }
        isPressed = true
        progress = 1
        anchor = Double(time)
    }

    /// Stops playing.
    public mutating func release() {
        isPressed = false
    }

    /// When the next beat is due. It is in the past when the caller is late.
    /// nil while nothing is pressed or no rate is known.
    public var nextBeat: Milliseconds? {
        // The tolerance keeps tiny errors of floating-point numbers from adding a whole millisecond.
        due.map { Milliseconds(($0 - 0.001).rounded(.up)) }
    }

    private var due: Double? {
        guard isPressed, let interval else { return nil }
        let time = anchor + (1 - progress) * interval
        return max(time, lastBeat.map { $0 + Double(Self.minimumGap) } ?? time)
    }

    /// Returns true when a beat has to be played now, and moves on to the next one.
    ///
    /// A small delay does not add up: the following beat keeps its place. After a long one, for example because
    /// the app was suspended, the missed beats are left out instead of being played in a burst.
    public mutating func takeBeat(at time: Milliseconds) -> Bool {
        guard let interval, let due, let next = nextBeat, next <= time else { return false }
        let isLate = Double(time) - due > interval / 2
        lastBeat = isLate ? Double(time) : due
        anchor = isLate ? Double(time) : due
        progress = 0
        return true
    }
}

/// `beat`: a recorded piece of heartbeat, at most 30 seconds long.
public struct BeatClip: Sendable, Hashable {
    public static let maximumLength: Milliseconds = 30_000

    /// The heart rate during each step.
    public let rates: [Int]
    /// The length of one step.
    public let step: Milliseconds

    /// Moves the rates into the range of `BeatScheduler` and cuts the clip after 30 seconds.
    /// Returns nil when there is no rate, or when a step is shorter than 100 ms or longer than the clip may be.
    public init?(rates: [Int], step: Milliseconds = 1_000) {
        guard !rates.isEmpty, (100...Self.maximumLength).contains(step) else { return nil }
        let range = BeatScheduler.rateRange
        self.rates = rates.prefix(Int(Self.maximumLength / step))
            .map { min(max($0, Int(range.lowerBound)), Int(range.upperBound)) }
        self.step = step
    }

    public var length: Milliseconds { Milliseconds(rates.count) * step }

    /// All beats as milliseconds since the start of the clip. The first one is 0.
    public var beats: [Milliseconds] {
        var scheduler = BeatScheduler()
        var result: [Milliseconds] = []
        scheduler.press(at: 0)
        for (index, rate) in rates.enumerated() {
            let begin = Milliseconds(index) * step
            scheduler.setRate(Double(rate), at: begin)
            while let beat = scheduler.nextBeat, beat < begin + step, scheduler.takeBeat(at: beat) {
                result.append(beat)
            }
        }
        return result
    }
}

extension BeatClip: Codable {
    private enum CodingKeys: String, CodingKey {
        case rates = "bpm"
        case step
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rates = try container.decode([WholeNumber].self, forKey: .rates)
        let step = try container.decode(WholeNumber.self, forKey: .step).value
        guard let clip = BeatClip(rates: rates.map { Int(min(max($0.value, 0), 999)) }, step: step) else {
            throw DecodingError.dataCorruptedError(
                forKey: .rates, in: container, debugDescription: "Impossible heartbeat clip")
        }
        self = clip
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rates, forKey: .rates)
        try container.encode(step, forKey: .step)
    }
}
