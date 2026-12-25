import Foundation

/// The current key of the pair and the ones from before a new pairing.
struct KeyRing: Sendable {
    private(set) var current: CoupleKeys
    private var older: [Int: CoupleKeys]

    init(current: CoupleKeys, older: [CoupleKeys]) {
        self.current = current
        self.older = Dictionary(older.map { ($0.epoch, $0) }, uniquingKeysWith: { $1 })
    }

    subscript(epoch: Int) -> CoupleKeys? {
        epoch == current.epoch ? current : older[epoch]
    }

    mutating func replaceCurrent(with keys: CoupleKeys) {
        older[current.epoch] = current
        older[keys.epoch] = nil
        current = keys
    }

    var hasOlderKeys: Bool { !older.isEmpty }

    /// The key for an epoch, or an error that names the missing one.
    func require(_ epoch: Int) throws(CoupleCryptoError) -> CoupleKeys {
        guard let keys = self[epoch] else { throw .otherEpoch(epoch) }
        return keys
    }

    /// Encrypts a content of an older epoch with the current key. nil when the key that sealed it is gone.
    func reseal(
        _ box: String, as context: BoxContext, from sender: Member, epoch: Int, by member: Member
    ) -> String? {
        guard let old = self[epoch], let content = try? old.openText(box, as: context, from: sender, epoch: epoch)
        else { return nil }
        return try? current.sealText(content, as: context, from: member)
    }
}

/// Turns answers of the server into updates: in order, without repetitions, and decrypted.
///
/// It is a value, so a copy can look ahead without changing what the original has seen.
struct LogReader: Sendable {
    let member: Member
    private(set) var position: SyncPosition
    /// The senders of the latest events. They reveal repeated events and receipts for the partner's own copies.
    private var senders: [String: Member] = [:]
    private var senderOrder: [String] = []
    private let memory = 500

    init(member: Member, position: SyncPosition) {
        self.member = member
        self.position = position
    }

    struct Reading {
        var updates: [SyncUpdate] = []
        /// Reading stopped before the first item that needs the key of this newer epoch.
        var missingEpoch: Int?
    }

    mutating func read(_ page: EventsPage, with keys: KeyRing) -> Reading {
        var reading = Reading()
        for item in page.items.sorted(by: { $0.seq < $1.seq }) where item.seq > position.seq {
            switch item {
            case .event(let event):
                if event.epoch > keys.current.epoch {
                    // The key will come from the own phone. Going on would lose this event for good.
                    reading.missingEpoch = event.epoch
                    return reading
                }
                if remember(event) { reading.updates.append(update(for: event, now: page.now, with: keys)) }
            case .receipt(let receipt):
                if senders[receipt.eventId] != member.partner { reading.updates.append(.receipt(receipt)) }
            case .unknown:
                break
            }
            position.seq = item.seq
        }
        return reading
    }

    mutating func read(_ page: StatePage, with keys: KeyRing) -> Reading {
        var reading = Reading()
        let known = position.stateRev
        for state in page.slots.sorted(by: { $0.rev < $1.rev }) where state.rev > known {
            if state.epoch > keys.current.epoch, !state.isDeleted {
                reading.missingEpoch = state.epoch
                position.stateRev = max(known, state.rev - 1)
                return reading
            }
            reading.updates.append(update(for: state, with: keys))
        }
        position.stateRev = max(known, page.rev)
        return reading
    }

    /// Decrypts one state value.
    func update(for state: SealedState, with keys: KeyRing) -> SyncUpdate {
        do throws(CoupleCryptoError) {
            let body = try state.isDeleted ? nil : keys.require(state.epoch).open(state)
            let received = ReceivedState(state, body: body)
            return state.sender == member ? .ownState(received) : .partnerState(received)
        } catch {
            return .unreadable(
                UnreadableItem(
                    source: .state(state.slot), sender: state.sender, position: state.rev, reason: error))
        }
    }

    private func update(for event: SealedEvent, now: Timestamp, with keys: KeyRing) -> SyncUpdate {
        do throws(CoupleCryptoError) {
            let content = try keys.require(event.epoch).open(event)
            let received = ReceivedEvent(event, content: content, now: now)
            return event.sender == member ? .ownEvent(received) : .partnerEvent(received)
        } catch {
            return .unreadable(
                UnreadableItem(
                    source: .event(id: event.id), sender: event.sender, position: event.seq, reason: error))
        }
    }

    /// Returns false when the event was read before.
    private mutating func remember(_ event: SealedEvent) -> Bool {
        guard senders.updateValue(event.sender, forKey: event.id) == nil else { return false }
        senderOrder.append(event.id)
        if senderOrder.count > memory {
            for id in senderOrder.prefix(memory / 2) { senders[id] = nil }
            senderOrder.removeFirst(memory / 2)
        }
        return true
    }
}
