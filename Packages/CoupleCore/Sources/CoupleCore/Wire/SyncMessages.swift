import Foundation

// MARK: - Events

/// `POST /v1/events`
public struct PostEventRequest: Codable, Sendable, Hashable {
    /// A lowercase UUID chosen by the client. Sending the same one again is safe.
    public var id: String
    public var epoch: Int
    public var notify: NotifyKind
    /// The end of the partner's quiet hours. There is no notification before this time, but an open app gets the
    /// event at once. The server refuses a time that is more than 24 hours ahead.
    public var later: Timestamp?
    public var box: String

    public init(id: String, epoch: Int, notify: NotifyKind, later: Timestamp? = nil, box: String) {
        self.id = id
        self.epoch = epoch
        self.notify = notify
        self.later = later
        self.box = box
    }
}

/// The answer to `POST /v1/events`.
public struct PostEventResponse: Codable, Sendable, Hashable {
    public var seq: Int64

    public init(seq: Int64) {
        self.seq = seq
    }
}

/// An event as the server stores it. `CoupleKeys` opens it.
public struct SealedEvent: Codable, Sendable, Hashable {
    /// The position in the log of this pair.
    public var seq: Int64
    public var id: String
    public var sender: Member
    public var epoch: Int
    /// nil when a newer client used a kind this version does not know.
    public var notify: NotifyKind?
    public var box: String
    /// When the server received the event.
    public var at: Timestamp

    public init(
        seq: Int64, id: String, sender: Member, epoch: Int, notify: NotifyKind?, box: String, at: Timestamp
    ) {
        self.seq = seq
        self.id = id
        self.sender = sender
        self.epoch = epoch
        self.notify = notify
        self.box = box
        self.at = at
    }

    private enum CodingKeys: String, CodingKey {
        case seq, id, sender, epoch, notify, box, at
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        seq = try container.decode(Int64.self, forKey: .seq)
        id = try container.decode(String.self, forKey: .id)
        sender = try container.decode(Member.self, forKey: .sender)
        epoch = try container.decode(Int.self, forKey: .epoch)
        notify = try? container.decode(NotifyKind.self, forKey: .notify)
        box = try container.decode(String.self, forKey: .box)
        at = try container.decode(Timestamp.self, forKey: .at)
    }
}

/// The server's note that a device of the partner has received an event.
public struct Receipt: Codable, Sendable, Hashable {
    public var seq: Int64
    public var eventId: String
    /// The first device that received it. nil when this version does not know the kind.
    public var device: DeviceKind?
    public var at: Timestamp

    public init(seq: Int64, eventId: String, device: DeviceKind?, at: Timestamp) {
        self.seq = seq
        self.eventId = eventId
        self.device = device
        self.at = at
    }

    private enum CodingKeys: String, CodingKey {
        case seq, eventId, device, at
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        seq = try container.decode(Int64.self, forKey: .seq)
        eventId = try container.decode(String.self, forKey: .eventId)
        device = try? container.decode(DeviceKind.self, forKey: .device)
        at = try container.decode(Timestamp.self, forKey: .at)
    }
}

/// One entry of the ordered log.
public enum LogItem: Sendable, Hashable {
    case event(SealedEvent)
    case receipt(Receipt)
    /// An entry this version cannot read. It still counts for the position in the log.
    case unknown(seq: Int64, kind: String)

    public var seq: Int64 {
        switch self {
        case .event(let event): return event.seq
        case .receipt(let receipt): return receipt.seq
        case .unknown(let seq, _): return seq
        }
    }
}

extension LogItem: Codable {
    private enum CodingKeys: String, CodingKey {
        case seq, kind
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let seq = try container.decode(Int64.self, forKey: .seq)
        let kind = (try? container.decode(String.self, forKey: .kind)) ?? ""
        switch kind {
        case "event":
            // One damaged entry must not block everything that comes after it.
            self = (try? SealedEvent(from: decoder)).map(LogItem.event) ?? .unknown(seq: seq, kind: kind)
        case "receipt":
            self = (try? Receipt(from: decoder)).map(LogItem.receipt) ?? .unknown(seq: seq, kind: kind)
        default:
            self = .unknown(seq: seq, kind: kind)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .event(let event):
            try container.encode("event", forKey: .kind)
            try event.encode(to: encoder)
        case .receipt(let receipt):
            try container.encode("receipt", forKey: .kind)
            try receipt.encode(to: encoder)
        case .unknown(let seq, let kind):
            try container.encode(seq, forKey: .seq)
            try container.encode(kind, forKey: .kind)
        }
    }
}

/// The answer to `GET /v1/events`.
public struct EventsPage: Codable, Sendable, Hashable {
    public var items: [LogItem]
    /// The newest position in the log, which may be beyond the last item of this page.
    public var latest: Int64
    /// The newest revision of the state values.
    public var stateRev: Int64
    /// The time on the server.
    public var now: Timestamp

    public init(items: [LogItem], latest: Int64, stateRev: Int64, now: Timestamp) {
        self.items = items
        self.latest = latest
        self.stateRev = stateRev
        self.now = now
    }
}

/// `POST /v1/receipts`
public struct PostReceiptsRequest: Codable, Sendable, Hashable {
    public var ids: [String]

    public init(ids: [String]) {
        self.ids = ids
    }
}

// MARK: - State

/// `PUT /v1/state/{slot}`
public struct PutStateRequest: Codable, Sendable, Hashable {
    public var epoch: Int
    /// The server ignores a value that is older than the one it has.
    public var at: Timestamp
    /// For `health`, `trend`, `location` and `cycle`: the `at` of the sharing settings that the value was made with.
    /// The server refuses it with `APIError.staleSettings` when it has newer settings, or none.
    public var settings: Timestamp?
    public var box: String

    public init(epoch: Int, at: Timestamp, settings: Timestamp? = nil, box: String) {
        self.epoch = epoch
        self.at = at
        self.settings = settings
        self.box = box
    }
}

/// The answer to `PUT /v1/state/{slot}`.
public struct PutStateResponse: Codable, Sendable, Hashable {
    public var rev: Int64

    public init(rev: Int64) {
        self.rev = rev
    }
}

/// A state value as the server stores it. `CoupleKeys` opens it.
public struct SealedState: Codable, Sendable, Hashable {
    /// Who wrote it. For `shared` this is whoever wrote last.
    public var sender: Member
    public var slot: Slot
    public var rev: Int64
    public var epoch: Int
    public var at: Timestamp
    /// nil when the value was deleted.
    public var box: String?

    public init(sender: Member, slot: Slot, rev: Int64, epoch: Int, at: Timestamp, box: String?) {
        self.sender = sender
        self.slot = slot
        self.rev = rev
        self.epoch = epoch
        self.at = at
        self.box = box
    }

    /// True when the owner stopped sharing this value.
    public var isDeleted: Bool { box == nil }

    private enum CodingKeys: String, CodingKey {
        case sender, slot, rev, epoch, at, box, deleted
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sender = try container.decode(Member.self, forKey: .sender)
        slot = try container.decode(Slot.self, forKey: .slot)
        rev = try container.decode(Int64.self, forKey: .rev)
        let deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        box = try deleted ? nil : container.decode(String.self, forKey: .box)
        epoch = try container.decodeIfPresent(Int.self, forKey: .epoch) ?? 0
        at = try container.decodeIfPresent(Timestamp.self, forKey: .at) ?? 0
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sender, forKey: .sender)
        try container.encode(slot, forKey: .slot)
        try container.encode(rev, forKey: .rev)
        try container.encode(epoch, forKey: .epoch)
        try container.encode(at, forKey: .at)
        if let box {
            try container.encode(box, forKey: .box)
        } else {
            try container.encode(true, forKey: .deleted)
        }
    }
}

/// The answer to `GET /v1/state`.
public struct StatePage: Codable, Sendable, Hashable {
    public var rev: Int64
    /// The values that changed since the requested revision. Slots this version does not know are left out.
    public var slots: [SealedState]

    public init(rev: Int64, slots: [SealedState]) {
        self.rev = rev
        self.slots = slots
    }

    private enum CodingKeys: String, CodingKey {
        case rev, slots
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rev = try container.decode(Int64.self, forKey: .rev)
        slots = try container.decode(Readable<SealedState>.self, forKey: .slots).elements
    }
}

// MARK: - Live sessions

/// `POST /v1/live/{session}`
public struct PostLiveRequest: Codable, Sendable, Hashable {
    /// Grows with every message of this device.
    public var n: Int64
    public var epoch: Int
    public var box: String

    public init(n: Int64, epoch: Int, box: String) {
        self.n = n
        self.epoch = epoch
        self.box = box
    }
}

/// A live message as the server passes it on. `CoupleKeys` opens it.
public struct SealedLiveItem: Codable, Sendable, Hashable {
    /// The server's position in this session.
    public var cursor: Int64
    public var sender: Member
    /// The sender's own number, which is part of the authenticated data.
    public var n: Int64
    public var epoch: Int
    public var box: String
    /// When the server received it.
    public var at: Timestamp

    public init(cursor: Int64, sender: Member, n: Int64, epoch: Int, box: String, at: Timestamp) {
        self.cursor = cursor
        self.sender = sender
        self.n = n
        self.epoch = epoch
        self.box = box
        self.at = at
    }

    private enum CodingKeys: String, CodingKey {
        case cursor = "c"
        case sender, n, epoch, box, at
    }
}

/// The answer to `GET /v1/live/{session}`.
public struct LivePage: Codable, Sendable, Hashable {
    public var items: [SealedLiveItem]
    /// Pass this as `after` in the next request.
    public var cursor: Int64
    /// The time on the server.
    public var now: Timestamp

    public init(items: [SealedLiveItem], cursor: Int64, now: Timestamp) {
        self.items = items
        self.cursor = cursor
        self.now = now
    }

    private enum CodingKeys: String, CodingKey {
        case items, cursor, now
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decode(Readable<SealedLiveItem>.self, forKey: .items).elements
        cursor = try container.decode(Int64.self, forKey: .cursor)
        now = try container.decode(Timestamp.self, forKey: .now)
    }
}
