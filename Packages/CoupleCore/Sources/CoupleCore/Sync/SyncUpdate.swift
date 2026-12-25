import Foundation

/// Something the app should know about. `SyncEngine.updates()` delivers these in order.
public enum SyncUpdate: Sendable, Hashable {
    /// Something from the partner.
    case partnerEvent(ReceivedEvent)
    /// An event of the same person, usually from their other device. It may also be one that this device sent,
    /// so merge by `id`.
    case ownEvent(ReceivedEvent)
    /// An event from the outbox has reached the server. When the partner has quiet hours, they are only notified
    /// after `quietUntil`: say "arrives in the morning" then. The time is the one on the server.
    case sent(id: String, seq: Int64, quietUntil: Timestamp? = nil)
    /// An event or state change was given up. Its content is lost.
    case notSent(id: String, reason: SendFailure)
    /// A device of the partner has received an event. The id may belong to an event of the other own device,
    /// or to one that this device no longer knows: ignore it then.
    case receipt(Receipt)
    /// A state value written by the partner. This includes `shared` when the partner wrote it last.
    case partnerState(ReceivedState)
    /// A state value written by the same person, usually on their other device.
    ///
    /// When it contains sharing settings, something may have been switched on there: `share(_:)` the health values,
    /// the trend, the location and the cycle again. Read `SyncEngine.sharing` for the screen with the switches.
    case ownState(ReceivedState)
    /// An entry that could not be opened. Nothing can be shown, but it is worth a line in the log.
    case unreadable(UnreadableItem)
    case status(ConnectionStatus)
    /// The store could not be read or written. Everything goes on from memory, but a restart may lose it.
    case storageFailed(String)
    /// The pair was deleted. The engine has stopped and emptied its store. Delete the keys and all other
    /// data, then go back to the pairing screen.
    case unpaired
}

/// A decrypted event with what the server knows about it.
public struct ReceivedEvent: Sendable, Hashable, Identifiable {
    public let id: String
    /// The position in the log.
    public let seq: Int64
    public let sender: Member
    /// nil when a newer client used a kind this version does not know.
    public let notify: NotifyKind?
    /// When the server received it.
    public let serverTime: Timestamp
    /// How old the event was when it arrived here, measured on the server clock only. Use it to decide whether
    /// a touch is still played or just listed.
    public let age: Milliseconds
    /// The time on the sender's device and the content.
    public let content: CoupleEvent

    init(_ event: SealedEvent, content: CoupleEvent, now: Timestamp) {
        id = event.id
        seq = event.seq
        sender = event.sender
        notify = event.notify
        serverTime = event.at
        age = max(0, now - event.at)
        self.content = content
    }

    public var body: EventBody { content.body }
}

/// A decrypted state value.
public struct ReceivedState: Sendable, Hashable {
    public let slot: Slot
    /// Who wrote it.
    public let sender: Member
    public let rev: Int64
    /// The time its writer gave to this version.
    public let at: Timestamp
    /// nil when the owner stopped sharing it: remove it from the screen at once.
    public let body: StateBody?

    init(_ state: SealedState, body: StateBody?) {
        slot = state.slot
        sender = state.sender
        rev = state.rev
        at = state.at
        self.body = body
    }
}

/// A log entry or state value that could not be opened.
public struct UnreadableItem: Sendable, Hashable {
    public enum Source: Sendable, Hashable {
        case event(id: String)
        case state(Slot)
    }

    public let source: Source
    public let sender: Member
    /// The position in the log, or the revision of the state.
    public let position: Int64
    public let reason: CoupleCryptoError
}

/// An event that `SyncEngine.send(_:)` has taken over.
public struct OutgoingEvent: Sendable, Hashable, Identifiable {
    public let id: String
    /// Set when the partner has quiet hours. They are not notified before this time, so say "arrives in the morning"
    /// instead of "sent". When they open the app earlier, they get the event at once.
    public let quietUntil: Timestamp?
}

/// Why `SyncEngine.send(_:)` did not take an event. Nothing was queued.
public enum SendError: Error, Sendable, Hashable {
    /// It cannot be encrypted, for example because it is too large.
    case unusable(CoupleCryptoError)
    /// Only for invitations: the partner has quiet hours until this time on the server, and as far as anyone can tell
    /// they do not have the app open.
    case quietHours(until: Timestamp)
}

/// Why something from the outbox was given up.
public enum SendFailure: Sendable, Hashable {
    /// The server refused it for good.
    case rejected(APIError)
    /// It was still waiting when its time to live ended.
    case expired
    /// The pair has a new key, and the old one is no longer there to open the waiting content.
    case keyChanged
    /// The event belongs to something that is switched off (`EventBody.sharingItem`).
    case notShared
}

/// What the connection is doing.
public enum ConnectionStatus: Sendable, Hashable {
    /// The loop is not running.
    case stopped
    /// The first request is on its way.
    case connecting
    /// The server answers. `short` means that this network does not allow long polls.
    case online(PollPolicy.Mode)
    /// The last request failed. The next attempt starts at this time on the device clock.
    /// Short interruptions are normal: wait a few seconds before showing this to anyone.
    case offline(nextAttempt: Timestamp)
    /// The pair has a newer key than this device: the one of this epoch, or a later one. Get it from the own phone and
    /// call `SyncEngine.update(keys:)`. Until then nothing is received or sent, and nothing is lost.
    case needsKey(epoch: Int)
    /// The server no longer accepts this device. The loop has stopped; ask the user to pair again.
    case needsPairing
}

/// The result of `SyncEngine.catchUp(_:)`.
public struct CatchUp: Sendable, Hashable {
    /// Everything new, in the same order and form as in `SyncEngine.updates()`.
    public var updates: [SyncUpdate]
    /// False when there was too much for one pass, or when the network failed in the middle. Another pass continues
    /// where this one ended.
    public var isComplete: Bool
    /// What is still waiting in the outbox.
    public var unsentCount: Int

    /// The partner's events among the updates.
    public var partnerEvents: [ReceivedEvent] {
        updates.compactMap { update in
            if case .partnerEvent(let event) = update { return event }
            return nil
        }
    }
}

/// How `SyncEngine.catchUp(_:)` treats what it finds.
public enum CatchUpMode: Sendable, Hashable {
    /// Handle it for good: store the new position and send the outbox. Only while the app is on the screen, because the
    /// server takes it as a sign that the app is open.
    case commit
    /// Only look: change nothing in the store, send nothing and confirm nothing to the server. For everything in the
    /// background: notification extensions, widgets, and the app itself when the system wakes it.
    case peek
}
