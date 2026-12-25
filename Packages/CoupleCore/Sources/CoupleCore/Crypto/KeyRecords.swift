import Foundation

/// What the iCloud Keychain keeps, so that a new phone can take over with `POST /v1/recover`.
public struct RecoveryRecord: Codable, Sendable, Hashable {
    public let member: Member
    public let keys: CoupleKeys
    public let recoverySecret: RecoverySecret

    public init(member: Member, keys: CoupleKeys, recoverySecret: RecoverySecret) {
        self.member = member
        self.keys = keys
        self.recoverySecret = recoverySecret
    }

    private enum CodingKeys: String, CodingKey {
        case coupleId, member, epoch, recoverySecret
        case rawKey = "K"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        member = try container.decode(Member.self, forKey: .member)
        recoverySecret = try container.decode(RecoverySecret.self, forKey: .recoverySecret)
        keys = try CoupleKeys(
            rawKey: container.decodeBytes(forKey: .rawKey), coupleId: container.decode(String.self, forKey: .coupleId),
            epoch: container.decode(Int.self, forKey: .epoch))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keys.coupleId, forKey: .coupleId)
        try container.encode(member, forKey: .member)
        try container.encode(Base64URL.encode(keys.rawKey), forKey: .rawKey)
        try container.encode(keys.epoch, forKey: .epoch)
        try container.encode(recoverySecret, forKey: .recoverySecret)
    }
}

/// What the phone sends to its own watch through WatchConnectivity. The watch keeps it in its Keychain.
///
/// Send it again after a new pairing: the epoch and the key have changed.
public struct WatchHandover: Codable, Sendable, Hashable {
    public let member: Member
    /// The watch's own credential from `CoupleAPI.addWatch()`, not the one of the phone.
    public let token: DeviceToken
    public let keys: CoupleKeys

    public init(member: Member, token: DeviceToken, keys: CoupleKeys) {
        self.member = member
        self.token = token
        self.keys = keys
    }

    private enum CodingKeys: String, CodingKey {
        case member, token, epoch
        case rawKey = "K"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        member = try container.decode(Member.self, forKey: .member)
        token = try container.decode(DeviceToken.self, forKey: .token)
        keys = try CoupleKeys(
            rawKey: container.decodeBytes(forKey: .rawKey), coupleId: token.coupleId,
            epoch: container.decode(Int.self, forKey: .epoch))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(member, forKey: .member)
        try container.encode(token, forKey: .token)
        try container.encode(Base64URL.encode(keys.rawKey), forKey: .rawKey)
        try container.encode(keys.epoch, forKey: .epoch)
    }
}

extension KeyedDecodingContainer {
    fileprivate func decodeBytes(forKey key: Key) throws -> Data {
        guard let bytes = Base64URL.decode(try decode(String.self, forKey: key)) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "Expected base64url")
        }
        return bytes
    }
}
