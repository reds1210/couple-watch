import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

/// The credential of one device: `{coupleId}.{deviceId}.{secret}`.
///
/// Printing it never shows the secret. Use `text` only to store it in the Keychain or to hand it to the watch.
public struct DeviceToken: Sendable, Hashable {
    public let coupleId: String
    public let deviceId: String
    private let secret: String

    /// Returns nil unless all three parts have the exact length and alphabet of the protocol.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, WireID.isSixteenBytes(parts[0]), WireID.isSixteenBytes(parts[1]),
            Base64URL.decode(String(parts[2]))?.count == 32
        else { return nil }
        coupleId = String(parts[0])
        deviceId = String(parts[1])
        secret = String(parts[2])
    }

    /// The full token, secret included.
    public var text: String { "\(coupleId).\(deviceId).\(secret)" }

    /// The value of the `Authorization` header.
    public var authorizationHeader: String { "Bearer \(text)" }

    /// What the server stores instead of the secret.
    public var secretHash: String {
        SecretHash.of(Base64URL.decode(secret) ?? Data())
    }
}

extension DeviceToken: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let token = DeviceToken(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Malformed device token")
        }
        self = token
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

extension DeviceToken: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "DeviceToken(device: \(deviceId))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["deviceId": deviceId]) }
}

/// The one-time secret that lets a new phone take over through `POST /v1/recover`.
///
/// Printing it never shows the value.
public struct RecoverySecret: Sendable, Hashable {
    /// 32 random bytes as base64url, for the Keychain and the recovery request.
    public let text: String
    private let bytes: Data

    /// Creates a new random secret.
    public init() {
        bytes = SecureRandom.bytes(32)
        text = Base64URL.encode(bytes)
    }

    /// Restores a stored secret. Returns nil unless it is exactly 32 bytes as base64url.
    public init?(_ text: String) {
        guard let bytes = Base64URL.decode(text), bytes.count == 32 else { return nil }
        self.bytes = bytes
        self.text = text
    }

    /// The `recoveryHash` that the server stores.
    public var hash: String { SecretHash.of(bytes) }
}

extension RecoverySecret: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let secret = RecoverySecret(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Malformed recovery secret")
        }
        self = secret
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

extension RecoverySecret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "RecoverySecret(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [] as [Mirror.Child]) }
}

/// `base64url(SHA-256(secret))`, the form in which the server keeps secrets.
public enum SecretHash {
    public static func of(_ secret: Data) -> String {
        Base64URL.encode(SHA256.hash(data: secret))
    }
}
