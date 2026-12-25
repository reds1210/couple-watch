import Foundation

/// Why a scanned or opened text is not a usable invitation.
public enum InviteLinkError: Error, Sendable, Hashable {
    /// Something else, for example the QR code of a shop.
    case notAnInvitation
    /// An invitation from a newer version of the app.
    case unsupportedVersion(String)
    /// An invitation with missing, repeated or damaged parts.
    case damaged
}

/// The content of the QR code: `couple://invite#v=1&i={inviteId}&k={public key}&s={secret}`.
///
/// The link contains the pairing secret, so it must not be logged or sent to a server. Printing a value
/// of this type never shows it.
public struct InviteLink: Sendable, Hashable {
    public let inviteId: String
    /// The pair this invitation belongs to, taken from `inviteId`.
    public let coupleId: String
    /// The X25519 public key of the inviting phone, 32 bytes.
    public let publicKey: Data
    let secret: Data

    private static let prefix = "couple://invite#"

    init(inviteId: String, publicKey: Data, secret: Data) throws(InviteLinkError) {
        guard let coupleId = WireID.coupleId(ofInvite: inviteId), publicKey.count == 32, secret.count == 32
        else { throw .damaged }
        self.inviteId = inviteId
        self.coupleId = coupleId
        self.publicKey = publicKey
        self.secret = secret
    }

    /// Reads a link. Every part must be there exactly once with its exact length. Unknown parts are ignored.
    public init(_ text: String) throws(InviteLinkError) {
        guard text.hasPrefix(Self.prefix) else { throw .notAnInvitation }
        var parts: [Substring: String] = [:]
        for part in text.dropFirst(Self.prefix.count).split(separator: "&", omittingEmptySubsequences: false) {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2, parts.updateValue(String(pair[1]), forKey: pair[0]) == nil
            else { throw .damaged }
        }
        guard let version = parts["v"] else { throw .damaged }
        guard version == String(ProtocolVersion.current) else { throw .unsupportedVersion(version) }
        guard let inviteId = parts["i"], let publicKey = parts["k"].flatMap(Base64URL.decode),
            let secret = parts["s"].flatMap(Base64URL.decode)
        else { throw .damaged }
        try self.init(inviteId: inviteId, publicKey: publicKey, secret: secret)
    }

    /// The text for the QR code or the share sheet.
    public var text: String {
        "\(Self.prefix)v=\(ProtocolVersion.current)&i=\(inviteId)"
            + "&k=\(Base64URL.encode(publicKey))&s=\(Base64URL.encode(secret))"
    }
}

extension InviteLink: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "InviteLink(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [] as [Mirror.Child]) }
}
