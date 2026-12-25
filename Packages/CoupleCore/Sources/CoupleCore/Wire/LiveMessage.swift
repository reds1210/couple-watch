import Foundation

/// The decrypted content of one live message (section 8 of the protocol).
public enum LiveMessage: Sendable, Hashable {
    /// The invitation was accepted. Both screens change at once.
    case join(at: Timestamp)
    /// Not now. The person who invited reads "I will get back to you", which is not a refusal.
    case later(at: Timestamp)
    /// A new heart rate, about every five seconds.
    case heartRate(bpm: Int, at: Timestamp)
    /// The finger went down on the screen, or was lifted.
    case hold(isDown: Bool, at: Timestamp)
    /// Breathing in step. `BreathPlan` turns it into phases.
    case breathe(BreathPlan)
    /// Progress of a shared workout.
    case move(bpm: Int, meters: Double, kilocalories: Double, at: Timestamp)
    case cheer(at: Timestamp)
    /// The partner left the session.
    case bye
    /// A kind that is newer than this app.
    case unknown(kind: String)

    /// Reads the plaintext of a live box.
    public init(plaintext: Data) throws {
        self = try WireJSON.decode(LiveMessage.self, from: plaintext)
    }

    /// The plaintext for a live box. Throws for `.unknown`, which cannot be written.
    public func plaintext() throws -> Data {
        try WireJSON.encode(self)
    }

    /// The `k` on the wire.
    public var kind: String {
        switch self {
        case .join: return "join"
        case .later: return "later"
        case .heartRate: return "hr"
        case .hold: return "hold"
        case .breathe: return "breathe"
        case .move: return "move"
        case .cheer: return "cheer"
        case .bye: return "bye"
        case .unknown(let kind): return kind
        }
    }
}

extension LiveMessage: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind = "k"
        case bpm, at, down, start
        case pattern = "p"
        case meters = "m"
        case kilocalories = "kcal"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "join":
            self = .join(at: try container.decode(Timestamp.self, forKey: .at))
        case "later":
            self = .later(at: try container.decode(Timestamp.self, forKey: .at))
        case "hr":
            self = .heartRate(
                bpm: try container.decodeWholeNumber(forKey: .bpm, in: 0...999),
                at: try container.decode(Timestamp.self, forKey: .at))
        case "hold":
            self = .hold(
                isDown: try container.decode(Bool.self, forKey: .down),
                at: try container.decode(Timestamp.self, forKey: .at))
        case "breathe":
            let start = try container.decode(Timestamp.self, forKey: .start)
            let pattern = try container.decode([WholeNumber].self, forKey: .pattern).map(\.value)
            guard let plan = BreathPlan(start: start, pattern: pattern) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .pattern, in: container, debugDescription: "Impossible breathing pattern")
            }
            self = .breathe(plan)
        case "move":
            self = .move(
                bpm: try container.decodeWholeNumber(forKey: .bpm, in: 0...999),
                meters: try container.decodeIfPresent(Double.self, forKey: .meters) ?? 0,
                kilocalories: try container.decodeIfPresent(Double.self, forKey: .kilocalories) ?? 0,
                at: try container.decode(Timestamp.self, forKey: .at))
        case "cheer":
            self = .cheer(at: try container.decode(Timestamp.self, forKey: .at))
        case "bye":
            self = .bye
        default:
            self = .unknown(kind: kind)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        switch self {
        case .heartRate(let bpm, let at):
            try container.encode(bpm, forKey: .bpm)
            try container.encode(at, forKey: .at)
        case .hold(let isDown, let at):
            try container.encode(isDown, forKey: .down)
            try container.encode(at, forKey: .at)
        case .breathe(let plan):
            try container.encode(plan.start, forKey: .start)
            try container.encode(plan.pattern, forKey: .pattern)
        case .move(let bpm, let meters, let kilocalories, let at):
            try container.encode(bpm, forKey: .bpm)
            try container.encode(meters, forKey: .meters)
            try container.encode(kilocalories, forKey: .kilocalories)
            try container.encode(at, forKey: .at)
        case .join(let at), .later(let at), .cheer(let at):
            try container.encode(at, forKey: .at)
        case .bye:
            break
        case .unknown(let kind):
            throw EncodingError.invalidValue(
                kind, .init(codingPath: container.codingPath, debugDescription: "An unknown message cannot be written"))
        }
    }
}
