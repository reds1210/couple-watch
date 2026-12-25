import Foundation

/// The newest state values of both people that this device knows, still encrypted.
struct KnownStates: Sendable {
    /// Every change up to this revision is contained.
    private(set) var rev: Int64 = 0
    private var values: [String: SealedState] = [:]

    init() {}

    /// - Parameter rev: The revision up to which the store has everything.
    init(stored: [SealedState], rev: Int64, member: Member) {
        for state in stored { values[state.storageKey] = state }
        // Nothing can be shared without the own settings. When they are missing, look for them from the beginning.
        self.rev = self[.settings, member] == nil ? 0 : rev
    }

    /// `shared` is the same for both people.
    subscript(slot: Slot, member: Member) -> SealedState? {
        values[SealedState.storageKey(slot, member)]
    }

    /// - Parameter since: The revision that the page was asked for.
    mutating func take(_ page: StatePage, since: Int64) {
        for state in page.slots where state.rev >= values[state.storageKey]?.rev ?? 0 {
            values[state.storageKey] = state
        }
        if since <= rev { rev = max(rev, page.rev) }
    }

    /// Remembers what this device has just written. Like the server, it ignores a value with an older time.
    ///
    /// The number of the revision stays the old one. Whatever the server reports next is therefore more recent.
    mutating func note(_ state: SealedState) {
        let known = values[state.storageKey]
        if let known, known.at > state.at { return }
        values[state.storageKey] = state
        values[state.storageKey]?.rev = known?.rev ?? 0
    }

    mutating func forget(_ slot: Slot, of member: Member) {
        values[SealedState.storageKey(slot, member)] = nil
    }
}

// MARK: - Own values

extension KnownStates {
    /// The sharing settings of the owner of this device, and the time that the server knows them by.
    func settings(of member: Member, with keys: KeyRing) -> (settings: SharingSettings, at: Timestamp)? {
        guard let state = self[.settings, member], case .settings(let settings)? = keys.body(of: state)
        else { return nil }
        return (settings, state.at)
    }

    /// The next own value on the server that must not stay as it is, for one of two reasons:
    ///
    /// - It contains something that is switched off. That happens when a switch was turned off on any own device, and
    ///   also when a device was interrupted while it was cleaning up.
    /// - It is sealed with a key from before a new pairing. The new phone of the partner cannot open it, so every
    ///   device that knows both keys seals it again.
    ///
    /// - Parameter removingUnreadable: Also delete values that nobody can check here, because their key is gone.
    func correction(for member: Member, with keys: KeyRing, removingUnreadable: Bool = false) -> StateCorrection? {
        let settings = self.settings(of: member, with: keys)?.settings
        for slot in Slot.allCases {
            guard let state = self[slot, member], !state.isDeleted, state.epoch <= keys.current.epoch,
                slot.followsSettings || state.epoch < keys.current.epoch
            else { continue }
            let content = keys.plaintext(of: state)
            if slot.followsSettings {
                guard let settings else { continue }
                if let body = content.flatMap({ try? StateBody(slot: slot, plaintext: $0) }) {
                    let shared = body.limited(to: settings)
                    if shared != body {
                        return StateCorrection(
                            slot: slot, content: shared.flatMap { try? $0.plaintext() }, at: state.at + 1)
                    }
                } else if removingUnreadable || slot.isOff(in: settings) {
                    return StateCorrection(slot: slot, content: nil, at: state.at + 1)
                }
            }
            if state.epoch < keys.current.epoch, let content {
                return StateCorrection(slot: slot, content: content, at: state.at)
            }
        }
        return nil
    }
}

/// What has to be written in the place of an own value.
struct StateCorrection: Sendable, Hashable {
    let slot: Slot
    /// The new plaintext. nil when the value has to be deleted.
    let content: Data?
    /// The time for the server. It belongs to the value that is corrected, so that nothing newer is ever replaced.
    let at: Timestamp
}

extension Slot {
    /// Whether nothing at all of such a value is shared.
    fileprivate func isOff(in settings: SharingSettings) -> Bool {
        switch self {
        case .health, .trend: return settings.healthItems.isEmpty
        case .location: return !settings.items.contains(.location)
        case .cycle: return !settings.items.contains(.cycle)
        case .profile, .settings, .mood, .shared: return false
        }
    }
}

extension KeyRing {
    /// The JSON of a state value. nil when it was deleted, or when none of the keys opens it.
    func plaintext(of state: SealedState) -> Data? {
        guard let box = state.box, let keys = self[state.epoch] else { return nil }
        return try? keys.openText(box, as: .state(state.slot), from: state.sender, epoch: state.epoch)
    }

    func body(of state: SealedState) -> StateBody? {
        plaintext(of: state).flatMap { try? StateBody(slot: state.slot, plaintext: $0) }
    }
}
