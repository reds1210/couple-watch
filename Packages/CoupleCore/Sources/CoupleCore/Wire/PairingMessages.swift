import Foundation

/// The `device` part of a registration request.
public struct DeviceDescription: Codable, Sendable, Hashable {
    public var kind: DeviceKind

    public init(kind: DeviceKind) {
        self.kind = kind
    }
}

/// `POST /v1/couples`
public struct CreateCoupleRequest: Codable, Sendable, Hashable {
    public var signupCode: String
    public var recoveryHash: String
    public var device: DeviceDescription

    public init(signupCode: String, recoveryHash: String, device: DeviceDescription) {
        self.signupCode = signupCode
        self.recoveryHash = recoveryHash
        self.device = device
    }
}

/// The answer to `POST /v1/couples` and `POST /v1/invites/claim`: a new member with a first device.
public struct Registration: Codable, Sendable, Hashable {
    public var coupleId: String
    public var member: Member
    public var deviceId: String
    public var token: DeviceToken
    public var epoch: Int

    public init(coupleId: String, member: Member, deviceId: String, token: DeviceToken, epoch: Int) {
        self.coupleId = coupleId
        self.member = member
        self.deviceId = deviceId
        self.token = token
        self.epoch = epoch
    }
}

/// `POST /v1/invites`
public struct CreateInviteRequest: Codable, Sendable, Hashable {
    /// The member whose lost phone is replaced. Leave out for the first pairing.
    public var replace: Member?

    public init(replace: Member? = nil) {
        self.replace = replace
    }
}

/// The answer to `POST /v1/invites`.
public struct Invite: Codable, Sendable, Hashable {
    public var inviteId: String
    public var expiresAt: Timestamp

    public init(inviteId: String, expiresAt: Timestamp) {
        self.inviteId = inviteId
        self.expiresAt = expiresAt
    }
}

/// `POST /v1/invites/claim`
public struct ClaimInviteRequest: Codable, Sendable, Hashable {
    public var inviteId: String
    /// The shared key, sealed for the inviting phone with `InviteLink.seal(_:)`.
    public var sealed: String
    public var recoveryHash: String
    public var device: DeviceDescription

    public init(inviteId: String, sealed: String, recoveryHash: String, device: DeviceDescription) {
        self.inviteId = inviteId
        self.sealed = sealed
        self.recoveryHash = recoveryHash
        self.device = device
    }
}

/// Where an invitation stands.
public enum InviteStatus: String, Codable, Sendable, Hashable, CaseIterable {
    case open, claimed, confirmed, cancelled, expired
}

/// The answer to `GET /v1/invites/{inviteId}`.
public struct InviteProgress: Codable, Sendable, Hashable {
    public var status: InviteStatus
    /// Only for the inviting phone, once the invitation is claimed.
    public var sealed: String?

    public init(status: InviteStatus, sealed: String? = nil) {
        self.status = status
        self.sealed = sealed
    }
}

/// `POST /v1/invites/confirm` and `POST /v1/invites/cancel`
public struct InviteReference: Codable, Sendable, Hashable {
    public var inviteId: String

    public init(inviteId: String) {
        self.inviteId = inviteId
    }
}

/// The answer to `POST /v1/invites/confirm`.
public struct InviteConfirmation: Codable, Sendable, Hashable {
    public var status: InviteStatus
    /// The epoch of the new shared key.
    public var epoch: Int

    public init(status: InviteStatus, epoch: Int) {
        self.status = status
        self.epoch = epoch
    }
}

/// `POST /v1/devices`
public typealias AddDeviceRequest = DeviceDescription

/// The answer to `POST /v1/devices` and `POST /v1/recover`.
public struct DeviceRegistration: Codable, Sendable, Hashable {
    public var deviceId: String
    public var token: DeviceToken
    /// The current epoch. Only present after a recovery.
    public var epoch: Int?

    public init(deviceId: String, token: DeviceToken, epoch: Int? = nil) {
        self.deviceId = deviceId
        self.token = token
        self.epoch = epoch
    }
}

/// `POST /v1/recover`
public struct RecoverRequest: Codable, Sendable, Hashable {
    public var coupleId: String
    public var member: Member
    public var recoverySecret: RecoverySecret
    public var device: DeviceDescription

    public init(coupleId: String, member: Member, recoverySecret: RecoverySecret, device: DeviceDescription) {
        self.coupleId = coupleId
        self.member = member
        self.recoverySecret = recoverySecret
        self.device = device
    }
}

/// `PUT /v1/devices/me/push`: the push tokens of this device.
public struct PushRegistration: Sendable, Hashable {
    /// Which Apple push server the tokens belong to. Development builds use the sandbox.
    public enum Environment: String, Codable, Sendable, Hashable {
        case sandbox, production
    }

    /// What should happen to one token. The bytes are the ones that the system hands to the app.
    public enum Change: Sendable, Hashable {
        /// Leave the stored token as it is; the field is not sent.
        case keep
        /// Delete the stored token; `null` is sent.
        case remove
        case set(Data)
    }

    public var alert: Change
    public var widgets: Change
    public var location: Change
    public var liveStart: Change
    public var environment: Environment

    public init(
        alert: Change = .keep, widgets: Change = .keep, location: Change = .keep, liveStart: Change = .keep,
        environment: Environment
    ) {
        self.alert = alert
        self.widgets = widgets
        self.location = location
        self.liveStart = liveStart
        self.environment = environment
    }
}

extension PushRegistration: Codable {
    private enum CodingKeys: String, CodingKey {
        case alert, widgets, location, liveStart, environment
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func change(_ key: CodingKeys) throws -> Change {
            guard container.contains(key) else { return .keep }
            guard let text = try container.decodeIfPresent(String.self, forKey: key) else { return .remove }
            guard let token = Hex.decode(text), !token.isEmpty else {
                throw DecodingError.dataCorruptedError(
                    forKey: key, in: container, debugDescription: "Expected a token in hexadecimal")
            }
            return .set(token)
        }
        alert = try change(.alert)
        widgets = try change(.widgets)
        location = try change(.location)
        liveStart = try change(.liveStart)
        environment = try container.decode(Environment.self, forKey: .environment)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let changes: [(CodingKeys, Change)] = [
            (.alert, alert), (.widgets, widgets), (.location, location), (.liveStart, liveStart),
        ]
        for (key, change) in changes {
            switch change {
            case .keep: break
            case .remove: try container.encodeNil(forKey: key)
            case .set(let token): try container.encode(Hex.encode(token), forKey: key)
            }
        }
        try container.encode(environment, forKey: .environment)
    }
}

/// The answer to `GET /v1/couple`.
public struct CoupleInfo: Codable, Sendable, Hashable {
    public struct Device: Codable, Sendable, Hashable {
        public var kind: DeviceKind
        /// When the device last had the app open, if it ever did. Work in the background does not count.
        public var lastSeenAt: Timestamp?

        public init(kind: DeviceKind, lastSeenAt: Timestamp? = nil) {
            self.kind = kind
            self.lastSeenAt = lastSeenAt
        }
    }

    public var member: Member
    public var epoch: Int
    /// True once both people have joined.
    public var paired: Bool
    /// The devices of the other person.
    public var partnerDevices: [Device]
    /// The time on the server.
    public var now: Timestamp

    public init(member: Member, epoch: Int, paired: Bool, partnerDevices: [Device], now: Timestamp) {
        self.member = member
        self.epoch = epoch
        self.paired = paired
        self.partnerDevices = partnerDevices
        self.now = now
    }

    /// True when the partner has the app open right now: on one of their devices it was open during the last 30 seconds.
    public var isPartnerActive: Bool {
        partnerDevices.contains { device in device.lastSeenAt.map { now - $0 <= 30_000 } ?? false }
    }

    private enum CodingKeys: String, CodingKey {
        case member, epoch, paired, partner, now
    }

    private struct Partner: Codable {
        var devices: [Device]

        init(devices: [Device]) {
            self.devices = devices
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            devices = try container.decodeIfPresent(Readable<Device>.self, forKey: .devices)?.elements ?? []
        }

        enum CodingKeys: String, CodingKey {
            case devices
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        member = try container.decode(Member.self, forKey: .member)
        epoch = try container.decode(Int.self, forKey: .epoch)
        paired = try container.decode(Bool.self, forKey: .paired)
        partnerDevices = try container.decodeIfPresent(Partner.self, forKey: .partner)?.devices ?? []
        now = try container.decode(Timestamp.self, forKey: .now)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(member, forKey: .member)
        try container.encode(epoch, forKey: .epoch)
        try container.encode(paired, forKey: .paired)
        try container.encode(Partner(devices: partnerDevices), forKey: .partner)
        try container.encode(now, forKey: .now)
    }
}
