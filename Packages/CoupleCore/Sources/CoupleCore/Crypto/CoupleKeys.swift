import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

/// Why something could not be encrypted or decrypted.
public enum CoupleCryptoError: Error, Sendable, Hashable {
    /// The shared key is not 32 bytes long, or the epoch is not positive.
    case invalidKey
    /// The box is not base64url, or it is too short to be a box.
    case malformedBox
    /// The box was changed, or it belongs to another key, sender, epoch, slot or identifier.
    case authenticationFailed
    /// The box was sealed with the key of this other epoch.
    case otherEpoch(Int)
    /// The box is genuine, but its content is not what the protocol describes.
    case unreadableContent
    /// The content does not fit into the size limits of the server.
    case tooLarge
}

/// What a box belongs to. It selects the subkey and becomes part of the authenticated data,
/// so a box cannot be moved to another place.
public enum BoxContext: Sendable, Hashable {
    case event(id: String)
    case state(Slot)
    case live(session: String, n: Int64)
    case blob(id: String)

    var purpose: String {
        switch self {
        case .event: return "event"
        case .state: return "state"
        case .live: return "live"
        case .blob: return "blob"
        }
    }

    /// The largest box of this kind that the server takes.
    var maximumSize: Int {
        switch self {
        case .event, .state: return WireLimits.maximumBoxSize
        case .live: return WireLimits.maximumLiveBoxSize
        case .blob: return WireLimits.maximumBlobSize
        }
    }

    var identifier: String {
        switch self {
        case .event(let id), .blob(let id): return id
        case .state(let slot): return slot.rawValue
        case .live(let session, let n): return "\(session)|\(n)"
        }
    }
}

/// The key `K` that the two people share, together with the pair and the epoch it belongs to.
///
/// `K` never goes to the server. Printing a value of this type never shows the key.
public struct CoupleKeys: Sendable, Hashable {
    public let coupleId: String
    /// The version of the key, starting at 1.
    public let epoch: Int
    /// The 32 bytes of `K`. Only for the Keychain, the pairing and the hand-over to the own watch.
    public let rawKey: Data

    public init(rawKey: Data, coupleId: String, epoch: Int) throws(CoupleCryptoError) {
        guard rawKey.count == 32, epoch > 0 else { throw .invalidKey }
        self.rawKey = rawKey
        self.coupleId = coupleId
        self.epoch = epoch
    }

    /// A new random `K`. The joining phone creates it.
    public static func newRawKey() -> Data {
        SecureRandom.bytes(32)
    }

    /// The six digits that both phones show after pairing. They must be the same.
    public var pairingCode: String {
        let bytes = derive(info: "couple/v1/sas", count: 4)
        let number = bytes.withUnsafeBytes { $0.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } }
        return Int(number % 1_000_000).padded(to: 6)
    }

    // MARK: Boxes as bytes

    /// Encrypts with AES-256-GCM: `nonce(12) || ciphertext || tag(16)`.
    public func seal(_ content: Data, as context: BoxContext, from sender: Member) throws(CoupleCryptoError) -> Data {
        try seal(content, as: context, from: sender, nonce: AES.GCM.Nonce())
    }

    /// Only for test vectors: a nonce must never be used twice with the same key.
    func seal(
        _ content: Data, as context: BoxContext, from sender: Member, nonce: AES.GCM.Nonce
    ) throws(CoupleCryptoError) -> Data {
        do {
            let box = try AES.GCM.seal(
                content, using: subkey(context.purpose, sender), nonce: nonce,
                authenticating: authenticatedData(context, sender))
            guard let combined = box.combined else { throw CoupleCryptoError.malformedBox }
            return combined
        } catch {
            throw .malformedBox
        }
    }

    /// Decrypts and verifies a box in the form of `seal(_:as:from:)`.
    public func open(_ box: Data, as context: BoxContext, from sender: Member) throws(CoupleCryptoError) -> Data {
        guard box.count >= WireLimits.sealingOverhead, let sealedBox = try? AES.GCM.SealedBox(combined: box)
        else { throw .malformedBox }
        do {
            return try AES.GCM.open(
                sealedBox, using: subkey(context.purpose, sender),
                authenticating: authenticatedData(context, sender))
        } catch {
            throw .authenticationFailed
        }
    }

    // MARK: Key derivation

    func subkey(_ purpose: String, _ sender: Member) -> SymmetricKey {
        derive(info: "couple/v1/\(purpose)/\(sender.rawValue)", count: 32)
    }

    func authenticatedData(_ context: BoxContext, _ sender: Member) -> Data {
        Data("couple/v1|\(context.purpose)|\(coupleId)|\(epoch)|\(sender.rawValue)|\(context.identifier)".utf8)
    }

    private func derive(info: String, count: Int) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: rawKey), salt: Data(coupleId.utf8), info: Data(info.utf8),
            outputByteCount: count)
    }
}

extension CoupleKeys: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "CoupleKeys(epoch: \(epoch))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["epoch": epoch]) }
}

// MARK: - Protocol content

extension CoupleKeys {
    /// Encrypts an event for `POST /v1/events`.
    public func seal(_ event: CoupleEvent, id: String, from sender: Member) throws(CoupleCryptoError) -> String {
        try sealText(plaintext(of: event.plaintext), as: .event(id: id), from: sender)
    }

    /// Encrypts a state value for `PUT /v1/state/{slot}`.
    public func seal(_ state: StateBody, from sender: Member) throws(CoupleCryptoError) -> String {
        try sealText(plaintext(of: state.plaintext), as: .state(state.slot), from: sender)
    }

    /// Encrypts a live message for `POST /v1/live/{session}`.
    public func seal(
        _ message: LiveMessage, session: String, n: Int64, from sender: Member
    ) throws(CoupleCryptoError) -> String {
        try sealText(plaintext(of: message.plaintext), as: .live(session: session, n: n), from: sender)
    }

    /// Encrypts a file for `PUT /v1/blobs/{blobId}`.
    public func sealBlob(_ content: Data, id: String, from sender: Member) throws(CoupleCryptoError) -> Data {
        guard content.count <= WireLimits.maximumBlobContent else { throw .tooLarge }
        return try seal(content, as: .blob(id: id), from: sender)
    }

    /// Decrypts an event from the log.
    public func open(_ event: SealedEvent) throws(CoupleCryptoError) -> CoupleEvent {
        try openEvent(event.box, id: event.id, from: event.sender, epoch: event.epoch)
    }

    /// Decrypts an event from a push notification. Returns nil when the push did not include the box.
    public func open(_ push: PushEvent) throws(CoupleCryptoError) -> CoupleEvent? {
        guard let box = push.box else { return nil }
        return try openEvent(box, id: push.id, from: push.sender, epoch: push.epoch)
    }

    func openEvent(
        _ box: String, id: String, from sender: Member, epoch: Int
    ) throws(CoupleCryptoError) -> CoupleEvent {
        let content = try openText(box, as: .event(id: id), from: sender, epoch: epoch)
        return try read { try CoupleEvent(plaintext: content) }
    }

    /// Decrypts a state value. Returns nil when it was deleted.
    public func open(_ state: SealedState) throws(CoupleCryptoError) -> StateBody? {
        guard let box = state.box else { return nil }
        let content = try openText(box, as: .state(state.slot), from: state.sender, epoch: state.epoch)
        return try read { try StateBody(slot: state.slot, plaintext: content) }
    }

    /// Decrypts a live message of a session.
    public func open(_ item: SealedLiveItem, session: String) throws(CoupleCryptoError) -> LiveMessage {
        let content = try openText(
            item.box, as: .live(session: session, n: item.n), from: item.sender, epoch: item.epoch)
        return try read { try LiveMessage(plaintext: content) }
    }

    /// Decrypts a file from `GET /v1/blobs/{blobId}`. The sender is the sender of the event that names the blob.
    public func openBlob(_ box: Data, id: String, from sender: Member) throws(CoupleCryptoError) -> Data {
        try open(box, as: .blob(id: id), from: sender)
    }

    /// The text form of a box, checked against the size limit.
    func sealText(_ content: Data, as context: BoxContext, from sender: Member) throws(CoupleCryptoError) -> String {
        guard content.count <= context.maximumSize - WireLimits.sealingOverhead else { throw .tooLarge }
        return Base64URL.encode(try seal(content, as: context, from: sender))
    }

    func openText(
        _ box: String, as context: BoxContext, from sender: Member, epoch: Int
    ) throws(CoupleCryptoError) -> Data {
        guard epoch == self.epoch else { throw .otherEpoch(epoch) }
        guard let bytes = Base64URL.decode(box) else { throw .malformedBox }
        return try open(bytes, as: context, from: sender)
    }

    private func plaintext(of encode: () throws -> Data) throws(CoupleCryptoError) -> Data {
        do { return try encode() } catch { throw .unreadableContent }
    }

    private func read<Content>(_ decode: () throws -> Content) throws(CoupleCryptoError) -> Content {
        do { return try decode() } catch { throw .unreadableContent }
    }
}
