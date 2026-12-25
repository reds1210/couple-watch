import Foundation

/// Decides what may be shown of the partner's heart rate. It never pretends that an old value is still alive.
public struct HeartFeed: Sendable, Hashable {
    /// Without a new value for this long, the connection counts as interrupted.
    public static let timeout: Milliseconds = 15_000

    public enum State: Sendable, Hashable {
        /// There has been no value yet.
        case waiting
        /// A current value and its age. This is the only state in which beats may be played.
        case live(bpm: Int, age: Milliseconds)
        /// No new value for 15 seconds. The last one may only be shown together with its age.
        case reconnecting(lastBpm: Int, age: Milliseconds)
        /// The partner left, or the session was closed here.
        case ended
    }

    private struct Value: Sendable, Hashable {
        let bpm: Int
        let at: Timestamp
    }

    private var latest: Value?
    private var isEnded = false

    public init() {}

    /// Takes over a value.
    ///
    /// - Parameter time: When it was sent, on the clock of this device: `ReceivedLiveMessage.deviceTime`. A value
    ///   that spent a long time on the way is therefore old when it arrives. Older values than the latest are ignored.
    public mutating func receive(bpm: Int, at time: Timestamp) {
        guard !isEnded, bpm > 0 else { return }
        if let latest, latest.at > time { return }
        latest = Value(bpm: bpm, at: time)
    }

    /// Call it for `bye`, or when the user leaves. Later values are ignored.
    public mutating func end() {
        isEnded = true
    }

    public func state(at now: Timestamp) -> State {
        if isEnded { return .ended }
        guard let latest else { return .waiting }
        let age = max(0, now - latest.at)
        return age < Self.timeout ? .live(bpm: latest.bpm, age: age) : .reconnecting(lastBpm: latest.bpm, age: age)
    }

    /// When the state changes by itself if nothing arrives: set a timer for this moment. nil when it does not.
    public func nextChange(after now: Timestamp) -> Timestamp? {
        guard case .live = state(at: now), let latest else { return nil }
        return latest.at + Self.timeout
    }
}
