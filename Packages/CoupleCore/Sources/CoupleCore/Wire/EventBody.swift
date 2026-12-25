import Foundation

/// The decrypted content of one event.
public struct CoupleEvent: Sendable, Hashable {
    /// When it happened, in the sender's estimate of the server time.
    public var at: Timestamp
    public var body: EventBody

    public init(at: Timestamp, body: EventBody) {
        self.at = at
        self.body = body
    }

    /// Reads the plaintext of an event box.
    public init(plaintext: Data) throws {
        self = try WireJSON.decode(CoupleEvent.self, from: plaintext)
    }

    /// The plaintext for an event box. Throws for `.unknown`, which cannot be written.
    public func plaintext() throws -> Data {
        try WireJSON.encode(self)
    }
}

/// What an event says. Each case belongs to one `type` in section 7 of the protocol.
public enum EventBody: Sendable, Hashable {
    case touch(TouchBody)
    /// A recorded piece of heartbeat.
    case beat(BeatClip)
    /// An invitation to a live session.
    case live(LiveInvitation)
    case mood(MoodBody)
    case doodle(Doodle)
    case voice(VoiceBody)
    case arrive(ArrivalBody)
    case alert(AlertBody)
    /// A type, or a version of the format, that is newer than this app. Show nothing and carry on.
    case unknown(type: String)

    /// The `type` on the wire.
    public var type: String {
        switch self {
        case .touch: return "touch"
        case .beat: return "beat"
        case .live: return "live"
        case .mood: return "mood"
        case .doodle: return "doodle"
        case .voice: return "voice"
        case .arrive: return "arrive"
        case .alert: return "alert"
        case .unknown(let type): return type
        }
    }

    /// The `notify` value that section 7 assigns to this type. nil for `.unknown`.
    public var defaultNotify: NotifyKind? {
        switch self {
        case .touch, .live: return .touch
        case .beat, .mood, .doodle, .voice, .arrive: return .message
        case .alert: return .urgent
        case .unknown: return nil
        }
    }

    /// The switch that must be on before the partner may get an event of this type. nil for everything that a person
    /// sends on purpose.
    public var sharingItem: SharingItem? {
        switch self {
        case .alert: return .alert
        case .arrive: return .location
        case .touch, .beat, .live, .mood, .doodle, .voice, .unknown: return nil
        }
    }
}

extension CoupleEvent: Codable {
    private enum CodingKeys: String, CodingKey {
        case version = "v"
        case type, at, body
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        let version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        at = try container.decode(Timestamp.self, forKey: .at)
        guard version <= ProtocolVersion.current else {
            body = .unknown(type: type)
            return
        }
        switch type {
        case "touch": body = .touch(try container.decode(TouchBody.self, forKey: .body))
        case "beat": body = .beat(try container.decode(BeatClip.self, forKey: .body))
        case "live": body = .live(try container.decode(LiveInvitation.self, forKey: .body))
        case "mood": body = .mood(try container.decode(MoodBody.self, forKey: .body))
        case "doodle": body = .doodle(try container.decode(Doodle.self, forKey: .body))
        case "voice": body = .voice(try container.decode(VoiceBody.self, forKey: .body))
        case "arrive": body = .arrive(try container.decode(ArrivalBody.self, forKey: .body))
        case "alert": body = .alert(try container.decode(AlertBody.self, forKey: .body))
        default: body = .unknown(type: type)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ProtocolVersion.current, forKey: .version)
        try container.encode(body.type, forKey: .type)
        try container.encode(at, forKey: .at)
        switch body {
        case .touch(let content): try container.encode(content, forKey: .body)
        case .beat(let content): try container.encode(content, forKey: .body)
        case .live(let content): try container.encode(content, forKey: .body)
        case .mood(let content): try container.encode(content, forKey: .body)
        case .doodle(let content): try container.encode(content, forKey: .body)
        case .voice(let content): try container.encode(content, forKey: .body)
        case .arrive(let content): try container.encode(content, forKey: .body)
        case .alert(let content): try container.encode(content, forKey: .body)
        case .unknown(let type):
            throw EncodingError.invalidValue(
                type, .init(codingPath: container.codingPath, debugDescription: "An unknown event cannot be written"))
        }
    }
}

// MARK: - Bodies

/// `touch`: a tapped rhythm.
public struct TouchBody: Codable, Sendable, Hashable {
    public var pattern: TouchPattern
    /// The id of the event this one answers.
    public var replyTo: String?

    public init(pattern: TouchPattern, replyTo: String? = nil) {
        self.pattern = pattern
        self.replyTo = replyTo
    }

    private enum CodingKeys: String, CodingKey {
        case pattern = "p"
        case replyTo = "re"
    }
}

/// `live`: an invitation to join a live session.
public struct LiveInvitation: Codable, Sendable, Hashable {
    /// An invitation is valid for two minutes.
    public static let lifetime: Milliseconds = 120_000

    /// The session to pass to `LiveChannel`.
    public var session: String
    public var kind: LiveKind

    public init(session: String = WireID.session(), kind: LiveKind) {
        self.session = session
        self.kind = kind
    }

    private enum CodingKeys: String, CodingKey {
        case session = "s"
        case kind = "k"
    }
}

/// What a live session is for. Other values may come from a newer version.
public struct LiveKind: RawRepresentable, Codable, Sendable, Hashable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let heart = LiveKind(rawValue: "heart")
    public static let hold = LiveKind(rawValue: "hold")
    public static let breathe = LiveKind(rawValue: "breathe")
    public static let workout = LiveKind(rawValue: "workout")
    /// A date: both watches record for themselves, and the session only carries `join`, `later` and `bye`.
    public static let date = LiveKind(rawValue: "date")
}

/// How someone feels. A value that is not in `all` may come from a newer version: show it as if there was no mood.
public struct Mood: RawRepresentable, Codable, Sendable, Hashable {
    /// The name on the wire.
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let calm = Mood(rawValue: "calm")
    public static let happy = Mood(rawValue: "happy")
    public static let miss = Mood(rawValue: "miss")
    public static let excited = Mood(rawValue: "excited")
    public static let relaxed = Mood(rawValue: "relaxed")
    public static let focused = Mood(rawValue: "focused")
    public static let tired = Mood(rawValue: "tired")
    public static let nervous = Mood(rawValue: "nervous")
    public static let sad = Mood(rawValue: "sad")
    public static let annoyed = Mood(rawValue: "annoyed")
    public static let angry = Mood(rawValue: "angry")
    public static let unwell = Mood(rawValue: "unwell")

    /// The moods this version knows, in the order of the protocol.
    public static let all: [Mood] = [
        calm, happy, miss, excited, relaxed, focused, tired, nervous, sad, annoyed, angry, unwell,
    ]

    /// False for a value from a newer version.
    public var isKnown: Bool { Self.all.contains(self) }
}

/// `mood`: a mood with an optional short text.
public struct MoodBody: Codable, Sendable, Hashable {
    public var mood: Mood
    /// At most 60 characters.
    public var text: String?

    /// Cuts the text to the allowed length. An empty text counts as none.
    public init(mood: Mood, text: String? = nil) {
        self.mood = mood
        self.text = Self.shortened(text)
    }

    private enum CodingKeys: String, CodingKey {
        case mood = "m"
        case text = "t"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            mood: try container.decode(Mood.self, forKey: .mood),
            text: try container.decodeIfPresent(String.self, forKey: .text))
    }

    private static func shortened(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return String(text.prefix(WireLimits.maximumMoodTextLength))
    }
}

/// `voice`: a voice message whose audio is stored as a blob.
public struct VoiceBody: Codable, Sendable, Hashable {
    /// The id for `CoupleAPI.blob(id:)`. Upload the blob before sending the event.
    public var blobId: String
    /// The length of the recording.
    public var duration: Milliseconds
    /// The outline of the loudness from beginning to end: at most 60 values from 0 to 100. nil when unknown.
    public let outline: [Int]?

    /// A longer outline is reduced to 60 values. Each of them is the loudest of its part, so peaks stay visible.
    public init(blobId: String, duration: Milliseconds, outline: [Int]? = nil) {
        self.blobId = blobId
        self.duration = min(max(duration, 0), WireLimits.maximumVoiceLength)
        self.outline = Self.reduced(outline)
    }

    private enum CodingKeys: String, CodingKey {
        case blobId = "blob"
        case duration = "ms"
        case outline = "w"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let outline = try? container.decode([WholeNumber].self, forKey: .outline)
        self.init(
            blobId: try container.decode(String.self, forKey: .blobId),
            duration: try container.decode(WholeNumber.self, forKey: .duration).value,
            outline: outline?.map { Int(min(max($0.value, 0), 100)) })
    }

    private static func reduced(_ values: [Int]?) -> [Int]? {
        guard let values, !values.isEmpty else { return nil }
        let count = min(values.count, WireLimits.maximumOutlineLength)
        return (0..<count).map { index in
            let part = values[index * values.count / count..<(index + 1) * values.count / count]
            return min(max(part.max() ?? 0, 0), 100)
        }
    }
}

/// `arrive`: someone reached one of their places.
public struct ArrivalBody: Codable, Sendable, Hashable {
    /// The kind of place, for example `home`.
    public var place: String
    /// The name the sender gave to the place.
    public var name: String?

    public init(place: String, name: String? = nil) {
        self.place = place
        self.name = name
    }
}

/// `alert`: something about the sender's health that the partner should see at once.
public struct AlertBody: Codable, Sendable, Hashable {
    public var kind: AlertKind
    /// The measured value, when the kind has one.
    public var value: Double?
    /// When it was measured.
    public var measuredAt: Timestamp

    public init(kind: AlertKind, value: Double? = nil, measuredAt: Timestamp) {
        self.kind = kind
        self.value = value
        self.measuredAt = measuredAt
    }

    private enum CodingKeys: String, CodingKey {
        case kind = "k"
        case value = "v"
        case measuredAt = "at"
    }
}

/// The reason for an alert. Show other values, which may come from a newer version, as a general alert.
public struct AlertKind: RawRepresentable, Codable, Sendable, Hashable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let highHeartRate = AlertKind(rawValue: "hr.high")
    public static let lowHeartRate = AlertKind(rawValue: "hr.low")
    public static let irregularRhythm = AlertKind(rawValue: "rhythm")
    public static let fall = AlertKind(rawValue: "fall")
}
