import Foundation

/// The decrypted content of one state value (section 9 of the protocol).
public enum StateBody: Sendable, Hashable {
    case profile(Profile)
    case settings(SharingSettings)
    case health(HealthSnapshot)
    case trend(HealthTrend)
    case location(SharedLocation)
    case mood(CurrentMood)
    case cycle(CycleInfo)
    case shared(SharedDates)

    /// Reads the plaintext of a state box.
    public init(slot: Slot, plaintext: Data) throws {
        switch slot {
        case .profile: self = .profile(try WireJSON.decode(Profile.self, from: plaintext))
        case .settings: self = .settings(try WireJSON.decode(SharingSettings.self, from: plaintext))
        case .health: self = .health(try WireJSON.decode(HealthSnapshot.self, from: plaintext))
        case .trend: self = .trend(try WireJSON.decode(HealthTrend.self, from: plaintext))
        case .location: self = .location(try WireJSON.decode(SharedLocation.self, from: plaintext))
        case .mood: self = .mood(try WireJSON.decode(CurrentMood.self, from: plaintext))
        case .cycle: self = .cycle(try WireJSON.decode(CycleInfo.self, from: plaintext))
        case .shared: self = .shared(try WireJSON.decode(SharedDates.self, from: plaintext))
        }
    }

    /// The plaintext for a state box.
    public func plaintext() throws -> Data {
        switch self {
        case .profile(let content): return try WireJSON.encode(Versioned(content))
        case .settings(let content): return try WireJSON.encode(Versioned(content))
        case .health(let content): return try WireJSON.encode(Versioned(content))
        case .trend(let content): return try WireJSON.encode(Versioned(content))
        case .location(let content): return try WireJSON.encode(Versioned(content))
        case .mood(let content): return try WireJSON.encode(Versioned(content))
        case .cycle(let content): return try WireJSON.encode(Versioned(content))
        case .shared(let content): return try WireJSON.encode(Versioned(content))
        }
    }

    /// The slot this value belongs to.
    public var slot: Slot {
        switch self {
        case .profile: return .profile
        case .settings: return .settings
        case .health: return .health
        case .trend: return .trend
        case .location: return .location
        case .mood: return .mood
        case .cycle: return .cycle
        case .shared: return .shared
        }
    }

    /// What the partner may see of this value with these settings. nil when nothing of it is shared.
    ///
    /// `SyncEngine.share(_:)` does this by itself.
    public func limited(to settings: SharingSettings) -> StateBody? {
        switch self {
        case .health(let content):
            let shared = content.limited(to: settings.healthItems)
            return shared.isEmpty ? nil : .health(shared)
        case .trend(let content):
            let shared = content.limited(to: settings.healthItems)
            return shared.isEmpty ? nil : .trend(shared)
        case .location:
            return settings.items.contains(.location) ? self : nil
        case .cycle:
            return settings.items.contains(.cycle) ? self : nil
        case .profile, .settings, .mood, .shared:
            return self
        }
    }
}

/// Adds the `"v":1` that every state value carries.
private struct Versioned<Content: Encodable>: Encodable {
    let content: Content

    init(_ content: Content) {
        self.content = content
    }

    private enum CodingKeys: String, CodingKey {
        case version = "v"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ProtocolVersion.current, forKey: .version)
        try content.encode(to: encoder)
    }
}

/// `profile`: how someone wants to be called, and when not to disturb them.
public struct Profile: Codable, Sendable, Hashable {
    public var name: String
    /// nil when no quiet hours are set.
    public var quietHours: QuietHours?
    /// The IANA name of the time zone the person is in, for example `Asia/Taipei`.
    public var timeZoneName: String?

    public init(name: String, quietHours: QuietHours? = nil, timeZoneName: String? = nil) {
        self.name = name
        self.quietHours = quietHours
        self.timeZoneName = timeZoneName
    }

    /// nil when the name is missing or this system does not know it.
    public var timeZone: TimeZone? { timeZoneName.flatMap(TimeZone.init(identifier:)) }

    /// Whether the person has quiet hours at `time`, on their own clock.
    ///
    /// - Parameter fallback: The time zone to use when the profile has none that is known here.
    public func isQuiet(at time: Timestamp, fallback: TimeZone = .current) -> Bool {
        quietEnd(at: time, fallback: fallback) != nil
    }

    /// When the quiet hours end that the person has at `time`. nil when they have none then.
    public func quietEnd(at time: Timestamp, fallback: TimeZone = .current) -> Timestamp? {
        quietHours?.end(at: time, in: timeZone ?? fallback)
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case quietHours = "quiet"
        case timeZoneName = "tz"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        quietHours = try? container.decode(QuietHours.self, forKey: .quietHours)
        timeZoneName = try? container.decode(String.self, forKey: .timeZoneName)
    }
}

/// `trend`: up to seven days of daily values, oldest first.
public struct HealthTrend: Codable, Sendable, Hashable {
    public struct Day: Codable, Sendable, Hashable {
        public var day: CalendarDay
        /// Minutes asleep.
        public var sleep: Double?
        /// The average of the day.
        public var heartRate: Double?
        public var restingHeartRate: Double?
        public var heartRateVariability: Double?
        public var bloodOxygen: Double?
        public var respiratoryRate: Double?
        /// Difference from the personal baseline in °C.
        public var temperature: Double?
        public var steps: Double?

        /// A day without values. Set the ones that are known.
        public init(day: CalendarDay) {
            self.day = day
        }

        /// The value of each item that a trend can show.
        fileprivate static var values: [(HealthItem, WritableKeyPath<Day, Double?>)] {
            [
                (.sleep, \.sleep), (.heartRate, \.heartRate), (.restingHeartRate, \.restingHeartRate),
                (.heartRateVariability, \.heartRateVariability), (.bloodOxygen, \.bloodOxygen),
                (.respiratoryRate, \.respiratoryRate), (.temperature, \.temperature), (.steps, \.steps),
            ]
        }

        private enum CodingKeys: String, CodingKey {
            case day = "d"
            case sleep
            case heartRate = "hr"
            case restingHeartRate = "rhr"
            case heartRateVariability = "hrv"
            case bloodOxygen = "spo2"
            case respiratoryRate = "resp"
            case temperature = "temp"
            case steps
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            func value(_ key: CodingKeys) -> Double? { try? container.decode(Double.self, forKey: key) }
            day = try container.decode(CalendarDay.self, forKey: .day)
            sleep = value(.sleep)
            heartRate = value(.heartRate)
            restingHeartRate = value(.restingHeartRate)
            heartRateVariability = value(.heartRateVariability)
            bloodOxygen = value(.bloodOxygen)
            respiratoryRate = value(.respiratoryRate)
            temperature = value(.temperature)
            steps = value(.steps)
        }
    }

    public let days: [Day]

    /// Sorts the days and keeps the newest seven.
    public init(days: [Day]) {
        self.days = Array(days.sorted { $0.day < $1.day }.suffix(WireLimits.maximumTrendDays))
    }

    /// The same days with only the shared items.
    public func limited(to sharedItems: Set<HealthItem>) -> HealthTrend {
        HealthTrend(
            days: days.map { day in
                var day = day
                for (item, value) in Day.values where !sharedItems.contains(item) { day[keyPath: value] = nil }
                return day
            })
    }

    /// The items that have a value on at least one day.
    public var items: Set<HealthItem> {
        Set(Day.values.filter { _, value in days.contains { $0[keyPath: value] != nil } }.map { $0.0 })
    }

    public var isEmpty: Bool { items.isEmpty }

    private enum CodingKeys: String, CodingKey {
        case days
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(days: try container.decode(Readable<Day>.self, forKey: .days).elements)
    }
}

/// `location`: where someone is, as precisely as they chose to share it.
public struct SharedLocation: Codable, Sendable, Hashable {
    /// Degrees.
    public var latitude: Double
    /// Degrees.
    public var longitude: Double
    /// Radius of uncertainty in metres.
    public var accuracy: Double
    public var at: Timestamp

    public init(latitude: Double, longitude: Double, accuracy: Double, at: Timestamp) {
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.at = at
    }

    /// The position for `Geo`, or nil when the numbers are not a place on Earth.
    public var point: GeoPoint? { GeoPoint(latitude: latitude, longitude: longitude) }

    private enum CodingKeys: String, CodingKey {
        case latitude = "lat"
        case longitude = "lon"
        case accuracy = "acc"
        case at
    }
}

/// `mood`: the mood that stays visible until it is changed.
public struct CurrentMood: Codable, Sendable, Hashable {
    public var mood: Mood
    public var at: Timestamp

    public init(mood: Mood, at: Timestamp) {
        self.mood = mood
        self.at = at
    }

    private enum CodingKeys: String, CodingKey {
        case mood = "m"
        case at
    }
}

/// `cycle`: recent periods and a prediction of the next one.
public struct CycleInfo: Codable, Sendable, Hashable {
    public struct Period: Codable, Sendable, Hashable {
        public var start: CalendarDay
        /// nil while the period is still going on.
        public var end: CalendarDay?

        public init(start: CalendarDay, end: CalendarDay? = nil) {
            self.start = start
            self.end = end
        }
    }

    public var periods: [Period]
    /// An estimate, never a fact. See `CyclePredictor`.
    public var next: CyclePrediction?

    public init(periods: [Period], next: CyclePrediction? = nil) {
        self.periods = periods
        self.next = next
    }

    private enum CodingKeys: String, CodingKey {
        case periods = "last"
        case next
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        periods = try container.decodeIfPresent(Readable<Period>.self, forKey: .periods)?.elements ?? []
        next = try? container.decode(CyclePrediction.self, forKey: .next)
    }
}

/// `shared`: the dates that belong to both people. Either of them may write it.
public struct SharedDates: Codable, Sendable, Hashable {
    public struct Entry: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var name: String
        public var date: CalendarDay
        /// True for a date that comes back every year.
        public var isYearly: Bool

        public init(id: String = WireID.uuid(), name: String, date: CalendarDay, isYearly: Bool) {
            self.id = id
            self.name = name
            self.date = date
            self.isYearly = isYearly
        }

        private enum CodingKeys: String, CodingKey {
            case id, name, date
            case isYearly = "yearly"
        }
    }

    /// The day the two became a couple.
    public var since: CalendarDay?
    public var dates: [Entry]

    public init(since: CalendarDay? = nil, dates: [Entry] = []) {
        self.since = since
        self.dates = dates
    }

    private enum CodingKeys: String, CodingKey {
        case since, dates
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        since = try? container.decode(CalendarDay.self, forKey: .since)
        dates = try container.decodeIfPresent(Readable<Entry>.self, forKey: .dates)?.elements ?? []
    }
}
