/// What has become of an invitation to a live session, seen by the person who sent it.
public enum InvitationState: Sendable, Hashable {
    /// There is no answer yet. The invitation is valid until this time on the device clock.
    case waiting(until: Timestamp)
    /// The partner takes part.
    case joined
    /// The partner cannot right now and will get back. This is not a refusal.
    case answeredLater
    /// One of the two has left the session.
    case ended
    /// Nobody answered in time.
    case expired

    /// The state after a message from the partner.
    func after(_ message: LiveMessage) -> InvitationState {
        switch message {
        case .join:
            return .joined
        case .later:
            return .answeredLater
        case .bye:
            switch self {
            case .waiting, .joined: return .ended
            case .answeredLater, .ended, .expired: return self
            }
        case .heartRate, .hold, .breathe, .move, .cheer:
            // Whoever sends this is obviously there, even when `join` got lost on its way.
            switch self {
            case .waiting, .expired: return .joined
            case .joined, .answeredLater, .ended: return self
            }
        case .unknown:
            return self
        }
    }
}
