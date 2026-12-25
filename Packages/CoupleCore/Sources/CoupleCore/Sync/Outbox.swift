import Foundation

/// The items waiting to be sent, oldest first.
struct Outbox: Sendable {
    private struct Version: Hashable {
        let id: String
        let order: Int64

        init(_ item: OutboxItem) {
            id = item.id
            order = item.order
        }
    }

    private(set) var items: [OutboxItem] = []
    private var lastOrder: Int64 = 0
    /// What was sent, given up or replaced here. The store may still contain it for a moment.
    private var settled: Set<Version> = []

    /// Adds what is in the store: the items of an earlier run, and the ones that an extension could not send.
    /// The newer version of an item wins.
    mutating func merge(_ stored: [OutboxItem]) {
        for item in stored where !settled.contains(Version(item)) {
            guard let index = items.firstIndex(where: { $0.id == item.id }) else {
                items.append(item)
                continue
            }
            if items[index].order < item.order {
                settled.insert(Version(items[index]))
                items[index] = item
            }
        }
        items.sort { $0.order < $1.order }
        lastOrder = max(lastOrder, items.last?.order ?? 0)
    }

    /// A number that is higher than all before, even when the clock was set back.
    mutating func nextOrder(at now: Timestamp) -> Int64 {
        lastOrder = max(lastOrder + 1, now.milliseconds)
        return lastOrder
    }

    /// Adds an item behind all others. It takes the place of a waiting item with the same id.
    mutating func insert(_ item: OutboxItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) { settle(at: index) }
        items.append(item)
    }

    /// Returns false when exactly this item is no longer there, for example because a newer one replaced it.
    @discardableResult
    mutating func remove(_ item: OutboxItem) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == item.id && $0.order == item.order })
        else { return false }
        settle(at: index)
        return true
    }

    private mutating func settle(at index: Int) {
        settled.insert(Version(items.remove(at: index)))
    }

    func contains(_ item: OutboxItem) -> Bool {
        items.contains { $0.id == item.id && $0.order == item.order }
    }

    var firstEvent: OutboxItem? {
        items.first { $0.isEvent }
    }

    /// The change of the sharing settings, or else the oldest state value.
    ///
    /// The settings overtake everything else. Otherwise a value that was made before could still leave the device with
    /// something that was switched off in the meantime.
    var firstState: OutboxItem? {
        sharingChange ?? items.first { !$0.isEvent }
    }

    var sharingChange: OutboxItem? {
        items.first { if case .changeSharing = $0.content { true } else { false } }
    }

    mutating func removeAll() {
        items = []
    }
}

extension OutboxItem {
    /// The same item for the current key. nil when the key that sealed it is gone.
    func sealed(for keys: KeyRing, by member: Member) -> OutboxItem? {
        func reseal(_ box: String, as context: BoxContext) -> String? {
            keys.reseal(box, as: context, from: member, epoch: epoch, by: member)
        }
        guard epoch != keys.current.epoch else { return self }
        var item = self
        item.epoch = keys.current.epoch
        switch content {
        case .event(let notify, let box):
            guard let box = reseal(box, as: .event(id: id)) else { return nil }
            item.content = .event(notify: notify, box: box)
        case .putState(let slot, let writtenAt, let box):
            guard let box = reseal(box, as: .state(slot)) else { return nil }
            item.content = .putState(slot: slot, writtenAt: writtenAt, box: box)
        case .changeSharing(let writtenAt, let box):
            guard let box = reseal(box, as: .state(.settings)) else { return nil }
            item.content = .changeSharing(writtenAt: writtenAt, box: box)
        case .deleteState:
            break
        }
        return item
    }

    /// False for an item that none of the keys can open, for example one from an earlier pairing.
    func isReadable(with keys: KeyRing, by member: Member) -> Bool {
        func opens(_ box: String, as context: BoxContext) -> Bool {
            guard let keys = keys[epoch] else { return false }
            return (try? keys.openText(box, as: context, from: member, epoch: epoch)) != nil
        }
        switch content {
        case .event(_, let box): return opens(box, as: .event(id: id))
        case .putState(let slot, _, let box): return opens(box, as: .state(slot))
        case .changeSharing(_, let box): return opens(box, as: .state(.settings))
        case .deleteState: return true
        }
    }
}
