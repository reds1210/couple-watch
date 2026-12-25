import Foundation

/// The `health` state: what its owner shares, each item with its own time of measurement.
///
/// An item that cannot be read is treated as missing, so one new or damaged item never hides the others.
public struct HealthSnapshot: Sendable, Hashable {
    /// Beats per minute.
    public var heartRate: HealthValue?
    /// Beats per minute.
    public var restingHeartRate: HealthValue?
    public var heartRateVariability: HeartRateVariability?
    /// Percent.
    public var bloodOxygen: HealthValue?
    /// Breaths per minute.
    public var respiratoryRate: HealthValue?
    /// Difference from the personal baseline in °C.
    public var temperature: HealthValue?
    public var sleep: SleepSummary?
    public var steps: HealthValue?
    /// Steps of the day hour by hour. Shared together with `steps`.
    public var hourlySteps: HourlySteps?
    public var rings: ActivityRings?
    /// Sound level in dBA.
    public var noise: HealthValue?
    /// Minutes in daylight.
    public var daylight: HealthValue?

    /// An empty snapshot. Set the items that are known. `SyncEngine.share(_:)` leaves out what is switched off.
    public init() {}
}

/// The items of a `HealthSnapshot`. The raw value is the name on the wire. See `SharingItem` for the switches.
public enum HealthItem: String, Codable, Sendable, Hashable, CaseIterable {
    case heartRate = "hr"
    case restingHeartRate = "rhr"
    case heartRateVariability = "hrv"
    case bloodOxygen = "spo2"
    case respiratoryRate = "resp"
    case temperature = "temp"
    case sleep
    /// Also covers the steps hour by hour.
    case steps
    case rings
    case noise
    case daylight = "light"
}

/// A number and when it was measured.
public struct HealthValue: Codable, Sendable, Hashable {
    public var value: Double
    public var at: Timestamp

    public init(_ value: Double, at: Timestamp) {
        self.value = value
        self.at = at
    }

    private enum CodingKeys: String, CodingKey {
        case value = "v"
        case at
    }
}

/// Heart rate variability in milliseconds, with the method that produced it.
public struct HeartRateVariability: Codable, Sendable, Hashable {
    /// How the variability was calculated. Values of different methods must not be compared.
    public struct Method: RawRepresentable, Codable, Sendable, Hashable {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let rmssd = Method(rawValue: "rmssd")
        public static let sdnn = Method(rawValue: "sdnn")
    }

    public var value: Double
    public var method: Method
    public var at: Timestamp

    public init(_ value: Double, method: Method, at: Timestamp) {
        self.value = value
        self.method = method
        self.at = at
    }

    private enum CodingKeys: String, CodingKey {
        case value = "v"
        case method = "k"
        case at
    }
}

/// One night of sleep. Lengths are in minutes; a stage that was not recorded is nil.
public struct SleepSummary: Codable, Sendable, Hashable {
    /// The raw value is the letter on the wire.
    public enum Stage: String, Codable, Sendable, Hashable, CaseIterable {
        case core = "c"
        case deep = "d"
        case rem = "r"
        case awake = "w"
        /// Asleep, but the source did not say how. Stages of a newer version are read as this one.
        case asleep = "a"
    }

    /// An uninterrupted part of the night, written `["c", 45]` on the wire.
    public struct Part: Codable, Sendable, Hashable {
        public var stage: Stage
        public var minutes: Int

        public init(_ stage: Stage, minutes: Int) {
            self.stage = stage
            self.minutes = minutes
        }

        public init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            // Leaving out an unknown stage would move everything after it to a wrong time.
            stage = Stage(rawValue: try container.decode(String.self)) ?? .asleep
            minutes = Int(min(max(try container.decode(WholeNumber.self).value, 0), 2 * 24 * 60))
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.unkeyedContainer()
            try container.encode(stage)
            try container.encode(minutes)
        }
    }

    public var start: Timestamp
    public var end: Timestamp
    public var core: Int?
    public var deep: Int?
    public var rem: Int?
    public var awake: Int?
    /// The course of the night in order, beginning at `start`. nil when only the sums are known.
    public var parts: [Part]?

    public init(
        start: Timestamp, end: Timestamp, core: Int? = nil, deep: Int? = nil, rem: Int? = nil, awake: Int? = nil,
        parts: [Part]? = nil
    ) {
        self.start = start
        self.end = end
        self.core = core
        self.deep = deep
        self.rem = rem
        self.awake = awake
        self.parts = parts
    }

    /// Minutes asleep: the sum of the stages, or the time in bed without waking when there are no stages.
    public var minutesAsleep: Int {
        let stages = [core, deep, rem].compactMap(\.self)
        if !stages.isEmpty { return stages.reduce(0, +) }
        if let parts { return parts.filter { $0.stage != .awake }.reduce(0) { $0 + $1.minutes } }
        return max(0, Int(clamping: max(0, end - start) / 60_000) - (awake ?? 0))
    }

    /// When a part of `parts` begins and ends.
    public struct Stretch: Sendable, Hashable {
        public let stage: Stage
        public let start: Timestamp
        public let end: Timestamp
    }

    /// The parts with their times, for a chart. Empty when only the sums are known.
    public var timeline: [Stretch] {
        var time = start
        return (parts ?? []).map { part in
            let begin = time
            time = time + Milliseconds(part.minutes) * 60_000
            return Stretch(stage: part.stage, start: begin, end: time)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case start, end, core, deep, rem, awake
        case parts = "st"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let day = 0...2 * 24 * 60
        start = try container.decode(Timestamp.self, forKey: .start)
        end = try container.decode(Timestamp.self, forKey: .end)
        core = try container.decodeWholeNumberIfPresent(forKey: .core, in: day)
        deep = try container.decodeWholeNumberIfPresent(forKey: .deep, in: day)
        rem = try container.decodeWholeNumberIfPresent(forKey: .rem, in: day)
        awake = try container.decodeWholeNumberIfPresent(forKey: .awake, in: day)
        parts = try? container.decode([Part].self, forKey: .parts)
    }
}

/// The steps of one day on the calendar of the sender, hour by hour.
public struct HourlySteps: Codable, Sendable, Hashable {
    public let day: CalendarDay
    /// Always 24 values. The first one is the hour after midnight.
    public let steps: [Int]
    /// When it was measured.
    public let at: Timestamp

    /// Missing hours count as 0, further ones are dropped.
    public init(day: CalendarDay, steps: [Int], at: Timestamp) {
        self.day = day
        self.steps = (0..<24).map { $0 < steps.count ? max(0, steps[$0]) : 0 }
        self.at = at
    }

    private enum CodingKeys: String, CodingKey {
        case day = "d"
        case steps, at
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let steps = try container.decode([WholeNumber].self, forKey: .steps)
        self.init(
            day: try container.decode(CalendarDay.self, forKey: .day),
            steps: steps.map { Int(min(max($0.value, 0), 1_000_000)) },
            at: try container.decode(Timestamp.self, forKey: .at))
    }
}

/// The three activity values. Show them as numbers or bars, never inside Apple's ring design together
/// with someone else's data.
public struct ActivityRings: Codable, Sendable, Hashable {
    /// A value and its goal, written `[320, 500]` on the wire.
    public struct Progress: Codable, Sendable, Hashable {
        public var value: Double
        public var goal: Double

        public init(_ value: Double, of goal: Double) {
            self.value = value
            self.goal = goal
        }

        /// 1 means that the goal is reached. 0 when there is no goal.
        public var fraction: Double { goal > 0 ? value / goal : 0 }

        public init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            value = try container.decode(Double.self)
            goal = try container.decode(Double.self)
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.unkeyedContainer()
            try container.encode(value)
            try container.encode(goal)
        }
    }

    /// Kilocalories.
    public var move: Progress
    /// Minutes.
    public var exercise: Progress
    /// Hours.
    public var stand: Progress
    public var at: Timestamp

    public init(move: Progress, exercise: Progress, stand: Progress, at: Timestamp) {
        self.move = move
        self.exercise = exercise
        self.stand = stand
        self.at = at
    }

    private enum CodingKeys: String, CodingKey {
        case move
        case exercise = "ex"
        case stand, at
    }
}

extension HealthSnapshot: Codable {
    private enum CodingKeys: String, CodingKey {
        case heartRate = "hr"
        case restingHeartRate = "rhr"
        case heartRateVariability = "hrv"
        case bloodOxygen = "spo2"
        case respiratoryRate = "resp"
        case temperature = "temp"
        case sleep, steps
        case hourlySteps = "hours"
        case rings, noise
        case daylight = "light"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func item<Value: Decodable>(_ key: CodingKeys) -> Value? {
            try? container.decode(Value.self, forKey: key)
        }
        heartRate = item(.heartRate)
        restingHeartRate = item(.restingHeartRate)
        heartRateVariability = item(.heartRateVariability)
        bloodOxygen = item(.bloodOxygen)
        respiratoryRate = item(.respiratoryRate)
        temperature = item(.temperature)
        sleep = item(.sleep)
        steps = item(.steps)
        hourlySteps = item(.hourlySteps)
        rings = item(.rings)
        noise = item(.noise)
        daylight = item(.daylight)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(heartRate, forKey: .heartRate)
        try container.encodeIfPresent(restingHeartRate, forKey: .restingHeartRate)
        try container.encodeIfPresent(heartRateVariability, forKey: .heartRateVariability)
        try container.encodeIfPresent(bloodOxygen, forKey: .bloodOxygen)
        try container.encodeIfPresent(respiratoryRate, forKey: .respiratoryRate)
        try container.encodeIfPresent(temperature, forKey: .temperature)
        try container.encodeIfPresent(sleep, forKey: .sleep)
        try container.encodeIfPresent(steps, forKey: .steps)
        try container.encodeIfPresent(hourlySteps, forKey: .hourlySteps)
        try container.encodeIfPresent(rings, forKey: .rings)
        try container.encodeIfPresent(noise, forKey: .noise)
        try container.encodeIfPresent(daylight, forKey: .daylight)
    }
}

// MARK: - Merging

extension HealthSnapshot {
    /// Combines two sources, for example watch and phone: the newest value of each item wins.
    /// Items outside `sharedItems` are dropped, whichever side they came from.
    public func merged(with other: HealthSnapshot, sharing sharedItems: Set<HealthItem>) -> HealthSnapshot {
        var result = HealthSnapshot()
        func pick<Value: TimedItem>(_ item: HealthItem, _ value: WritableKeyPath<HealthSnapshot, Value?>) {
            guard sharedItems.contains(item) else { return }
            guard let mine = self[keyPath: value], let theirs = other[keyPath: value] else {
                result[keyPath: value] = self[keyPath: value] ?? other[keyPath: value]
                return
            }
            // On a tie the receiver wins, so merging the same data again changes nothing.
            result[keyPath: value] = theirs.measuredAt > mine.measuredAt ? theirs : mine
        }
        pick(.heartRate, \.heartRate)
        pick(.restingHeartRate, \.restingHeartRate)
        pick(.heartRateVariability, \.heartRateVariability)
        pick(.bloodOxygen, \.bloodOxygen)
        pick(.respiratoryRate, \.respiratoryRate)
        pick(.temperature, \.temperature)
        pick(.sleep, \.sleep)
        pick(.steps, \.steps)
        pick(.steps, \.hourlySteps)
        pick(.rings, \.rings)
        pick(.noise, \.noise)
        pick(.daylight, \.daylight)
        return result
    }

    /// The same snapshot with only the shared items.
    public func limited(to sharedItems: Set<HealthItem>) -> HealthSnapshot {
        merged(with: HealthSnapshot(), sharing: sharedItems)
    }

    /// The items that have a value.
    public var items: Set<HealthItem> {
        Set(HealthItem.allCases.filter { measuredAt($0) != nil })
    }

    /// When an item was measured, or nil when it is missing.
    public func measuredAt(_ item: HealthItem) -> Timestamp? {
        switch item {
        case .heartRate: return heartRate?.at
        case .restingHeartRate: return restingHeartRate?.at
        case .heartRateVariability: return heartRateVariability?.at
        case .bloodOxygen: return bloodOxygen?.at
        case .respiratoryRate: return respiratoryRate?.at
        case .temperature: return temperature?.at
        case .sleep: return sleep?.end
        case .steps: return steps?.at ?? hourlySteps?.at
        case .rings: return rings?.at
        case .noise: return noise?.at
        case .daylight: return daylight?.at
        }
    }

    public var isEmpty: Bool { items.isEmpty }
}

/// Something with a time of measurement, so that two sources can be compared.
private protocol TimedItem {
    var measuredAt: Timestamp { get }
}

extension HealthValue: TimedItem {
    fileprivate var measuredAt: Timestamp { at }
}

extension HeartRateVariability: TimedItem {
    fileprivate var measuredAt: Timestamp { at }
}

extension SleepSummary: TimedItem {
    fileprivate var measuredAt: Timestamp { end }
}

extension HourlySteps: TimedItem {
    fileprivate var measuredAt: Timestamp { at }
}

extension ActivityRings: TimedItem {
    fileprivate var measuredAt: Timestamp { at }
}
