import Foundation

/// One of the two people: `a` created the pair, `b` joined it.
public enum Member: String, Sendable, Hashable, Codable, CaseIterable {
    case a, b

    /// The other person.
    public var partner: Member { self == .a ? .b : .a }
}

/// The two kinds of devices that can hold a credential.
public enum DeviceKind: String, Sendable, Hashable, Codable, CaseIterable {
    case phone, watch
}

/// A state value of which only the newest version is kept. Everything except `shared` exists once per person.
public enum Slot: String, Sendable, Hashable, Codable, CaseIterable {
    case profile, settings, health, trend, location, mood, cycle, shared

    /// The server takes these only together with the version of the sharing settings that they were made with.
    var followsSettings: Bool {
        switch self {
        case .health, .trend, .location, .cycle: return true
        case .profile, .settings, .mood, .shared: return false
        }
    }
}

/// How the server should announce an event to the partner.
public enum NotifyKind: String, Sendable, Hashable, Codable, CaseIterable {
    /// The fast path for touches.
    case touch
    /// A normal notification.
    case message
    /// Phone and watch at the same time, time sensitive.
    case urgent
    /// No notification, only widgets are refreshed.
    case silent

    /// Whether the quiet hours of the recipient hold this kind back.
    ///
    /// `SyncEngine.send(_:)` uses it for the partner. A notification extension has to use it as well, because the
    /// sender may know an old profile: during the own quiet hours it shows such an event as `.passive` and without
    /// a sound.
    public var respectsQuietHours: Bool { self == .touch || self == .message }
}

/// Creates the identifiers that clients choose themselves.
public enum WireID {
    /// A new lowercase UUID, for events and blobs.
    public static func uuid() -> String {
        UUID().uuidString.lowercased()
    }

    /// 16 random bytes as base64url, for live sessions.
    public static func session() -> String {
        Base64URL.encode(SecureRandom.bytes(16))
    }

    /// True for the text form of exactly 16 bytes, as used by `coupleId` and `deviceId`.
    static func isSixteenBytes(_ text: some StringProtocol) -> Bool {
        text.utf8.count == 22 && Base64URL.decode(String(text))?.count == 16
    }

    /// The `coupleId` in front of the dot of an `inviteId`, or nil when the identifier is malformed.
    static func coupleId(ofInvite inviteId: String) -> String? {
        let parts = inviteId.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ isSixteenBytes($0) }) else { return nil }
        return String(parts[0])
    }
}

enum SecureRandom {
    /// `SystemRandomNumberGenerator` is cryptographically secure on Apple platforms and on Linux.
    static func bytes(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }
}

/// Size limits from sections 5 and 7 of the protocol.
public enum WireLimits {
    /// Largest event or state box, counted in bytes before base64url.
    public static let maximumBoxSize = 64 * 1024
    /// Largest box of a live message, counted in the same way.
    public static let maximumLiveBoxSize = 4 * 1024
    /// Largest encrypted file.
    public static let maximumBlobSize = 512 * 1024
    /// Nonce and tag that encryption adds to the content.
    public static let sealingOverhead = 12 + 16
    /// Largest event or state content (JSON) that still fits into a box.
    public static let maximumBoxContent = maximumBoxSize - sealingOverhead
    /// Largest file content that still fits into a blob.
    public static let maximumBlobContent = maximumBlobSize - sealingOverhead
    /// Longest `wait` in seconds for `GET /v1/events`.
    public static let maximumEventWait = 25
    /// How far ahead the `later` of an event may lie.
    public static let maximumDelay: Milliseconds = 24 * 60 * 60 * 1_000
    /// Longest text of a mood.
    public static let maximumMoodTextLength = 60
    /// Longest voice message.
    public static let maximumVoiceLength: Milliseconds = 30_000
    /// Most values in the loudness outline of a voice message.
    public static let maximumOutlineLength = 60
    /// Most days in the `trend` state.
    public static let maximumTrendDays = 7
}
