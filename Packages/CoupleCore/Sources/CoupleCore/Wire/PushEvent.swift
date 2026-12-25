import Foundation

/// The `e` object inside a push notification (section 6 of the protocol). `CoupleKeys` opens it.
public struct PushEvent: Codable, Sendable, Hashable {
    public var seq: Int64
    public var id: String
    public var sender: Member
    public var epoch: Int
    /// nil when the event was too large for a push. Fetch it with `SyncEngine.catchUp(_:)` in `.peek` mode.
    public var box: String?

    public init(seq: Int64, id: String, sender: Member, epoch: Int, box: String?) {
        self.seq = seq
        self.id = id
        self.sender = sender
        self.epoch = epoch
        self.box = box
    }

    private enum CodingKeys: String, CodingKey {
        case seq, id
        case sender = "s"
        case epoch = "ep"
        case box = "b"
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
