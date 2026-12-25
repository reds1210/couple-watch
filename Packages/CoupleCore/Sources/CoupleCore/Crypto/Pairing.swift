import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

/// The secrets of the inviting phone while an invitation is open.
///
/// 1. Create one, call `CoupleAPI.createInvite(replacing:)` and show `link(inviteId:name:)` as a QR code.
/// 2. Wait until `CoupleAPI.inviteProgress(id:)` says `claimed`, then `open(_:inviteId:)` the answer.
/// 3. Confirm the invitation, or cancel it when the answer cannot be opened.
public struct PairingInvite: Sendable {
    private let privateKey: Data
    private let secret: Data
    /// The X25519 public key that goes into the link, 32 bytes.
    public let publicKey: Data

    /// Creates a new key pair and a new secret. Use every invitation only once.
    public init() {
        let key = Curve25519.KeyAgreement.PrivateKey()
        privateKey = key.rawRepresentation
        publicKey = key.publicKey.rawRepresentation
        secret = SecureRandom.bytes(32)
    }

    /// Restores an invitation from `savedState`, for example after the app was restarted.
    public init(savedState: Data) throws(CoupleCryptoError) {
        guard savedState.count == 64 else { throw .invalidKey }
        try self.init(privateKey: Data(savedState.prefix(32)), secret: Data(savedState.suffix(32)))
    }

    init(privateKey: Data, secret: Data) throws(CoupleCryptoError) {
        guard secret.count == 32, let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
        else { throw .invalidKey }
        self.privateKey = privateKey
        self.secret = secret
        publicKey = key.publicKey.rawRepresentation
    }

    /// Both secrets as 64 bytes. Keep them in the Keychain and delete them when the invitation is over.
    public var savedState: Data { privateKey + secret }

    /// The link for the other person. Throws when the server's `inviteId` is malformed.
    ///
    /// - Parameter name: What the inviting person calls themselves. The other phone shows it before the pairing.
    public func link(inviteId: String, name: String? = nil) throws(InviteLinkError) -> InviteLink {
        try InviteLink(inviteId: inviteId, publicKey: publicKey, secret: secret, name: name)
    }

    /// Opens the `sealed` answer of the joining phone and returns the shared key `K`.
    ///
    /// Any failure means that the answer does not come from someone who saw the link: cancel the invitation.
    public func open(_ sealed: String, inviteId: String) throws(CoupleCryptoError) -> Data {
        guard let coupleId = WireID.coupleId(ofInvite: inviteId), let message = Base64URL.decode(sealed),
            message.count == 32 + 32 + 16
        else { throw .malformedBox }
        do {
            var recipient = try HPKE.Recipient(
                privateKey: Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey),
                ciphersuite: PairingCipher.suite, info: PairingCipher.info,
                encapsulatedKey: Data(message.prefix(32)), presharedKey: SymmetricKey(data: secret),
                presharedKeyIdentifier: Data(inviteId.utf8))
            return try recipient.open(Data(message.dropFirst(32)), authenticating: Data(coupleId.utf8))
        } catch {
            throw .authenticationFailed
        }
    }
}

extension PairingInvite: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "PairingInvite(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [] as [Mirror.Child]) }
}

extension InviteLink {
    /// Seals the shared key `K` for the inviting phone, for `POST /v1/invites/claim`.
    ///
    /// Create `K` with `CoupleKeys.newRawKey()`. The result is `base64url(enc(32) || ciphertext)`.
    public func seal(_ rawKey: Data) throws(CoupleCryptoError) -> String {
        guard rawKey.count == 32 else { throw .invalidKey }
        do {
            var sender = try HPKE.Sender(
                recipientKey: Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey),
                ciphersuite: PairingCipher.suite, info: PairingCipher.info,
                presharedKey: SymmetricKey(data: secret), presharedKeyIdentifier: Data(inviteId.utf8))
            let ciphertext = try sender.seal(rawKey, authenticating: Data(coupleId.utf8))
            return Base64URL.encode(sender.encapsulatedKey + ciphertext)
        } catch {
            throw .invalidKey
        }
    }
}

private enum PairingCipher {
    static var suite: HPKE.Ciphersuite { .Curve25519_SHA256_ChachaPoly }
    static let info = Data("couple/v1/pair".utf8)
}
