import Foundation

/// The `e` object inside a push notification (section 6 of the protocol).
///
/// A notification extension does this with it:
/// 1. Get the content: `CoupleKeys.open(_:)`, or `CoupleAPI.event(seq:)` when the event was too large for the push.
///    A `count` announces a whole night. `SyncEngine.catchUp(_:)` in `.peek` mode then returns all of its events.
/// 2. Write the text, and stay silent during the own quiet hours (`NotifyKind.respectsQuietHours`).
/// 3. Report the events with `CoupleAPI.postReceipts(ids:)`.
public struct PushEvent: Codable, Sendable, Hashable {
    public var seq: Int64
    public var id: String
    public var sender: Member
    public var epoch: Int
    /// nil when the event was too large for a push.
    public var box: String?
    /// Only in the notification at the end of the quiet hours: the number of events that it stands for. The other
    /// fields then belong to the newest of them.
    public var count: Int?

    public init(seq: Int64, id: String, sender: Member, epoch: Int, box: String?, count: Int? = nil) {
        self.seq = seq
        self.id = id
        self.sender = sender
        self.epoch = epoch
        self.box = box
        self.count = count
    }

    private enum CodingKeys: String, CodingKey {
        case seq, id
        case sender = "s"
        case epoch = "ep"
        case box = "b"
        case count = "c"
    }

    /// Reads the `userInfo` of a notification. Returns nil when it does not carry an event.
    public init?(userInfo: [AnyHashable: Any]) {
        guard let content = userInfo["e"], JSONSerialization.isValidJSONObject(content),
            let data = try? JSONSerialization.data(withJSONObject: content),
            let event = try? WireJSON.decode(PushEvent.self, from: data)
        else { return nil }
        self = event
    }
}
