import Foundation

/// The items waiting to be sent, oldest first.
struct Outbox: Sendable {
    private(set) var items: [OutboxItem] = []
    private var lastOrder: Int64 = 0

    /// Puts the items of an earlier run in front of the ones that were added since the start.
    mutating func restore(_ stored: [OutboxItem]) {
        let known = Set(items.map(\.id))
        items = (stored.filter { !known.contains($0.id) } + items).sorted { $0.order < $1.order }
        lastOrder = max(lastOrder, items.last?.order ?? 0)
    }

    /// A number that is higher than all before, even when the clock was set back.
    mutating func nextOrder(at now: Timestamp) -> Int64 {
        lastOrder = max(lastOrder + 1, now.milliseconds)
        return lastOrder
    }

    /// Adds an item behind all others. It takes the place of a waiting item with the same id.
    mutating func insert(_ item: OutboxItem) {
        items.removeAll { $0.id == item.id }
        items.append(item)
    }

    /// Returns false when exactly this item is no longer there, for example because a newer one replaced it.
    @discardableResult
    mutating func remove(_ item: OutboxItem) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == item.id && $0.order == item.order })
        else { return false }
        items.remove(at: index)
        return true
    }

    func contains(_ item: OutboxItem) -> Bool {
        items.contains { $0.id == item.id && $0.order == item.order }
    }

    func first(isEvent: Bool) -> OutboxItem? {
        items.first { $0.isEvent == isEvent }
    }

    mutating func removeAll() {
        items = []
    }
}

extension OutboxItem {
    /// The same item for the current key. nil when the key that sealed it is gone.
    func sealed(for keys: KeyRing, by member: Member) -> OutboxItem? {
        func reseal(_ box: String, as context: BoxContext) -> String? {
            guard let old = keys[epoch],
                let content = try? old.openText(box, as: context, from: member, epoch: epoch)
            else { return nil }
            return try? keys.current.sealText(content, as: context, from: member)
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
        case .deleteState: return true
        }
    }
}
