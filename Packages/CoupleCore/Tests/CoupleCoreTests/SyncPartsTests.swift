import Foundation
import Testing

@testable import CoupleCore

@Suite struct BackoffTests {
    @Test func growsUpToTheMaximum() {
        var backoff = Backoff(first: 1, maximum: 60)
        let shortest = (0..<9).map { _ in backoff.next(using: FixedRandomSource(fraction: 0)) }
        #expect(shortest == [0.5, 1, 2, 4, 8, 16, 30, 30, 30].map { .milliseconds(Int($0 * 1_000)) })
        backoff.reset()
        #expect(backoff.failures == 0)
        let longest = (0..<8).map { _ in backoff.next(using: FixedRandomSource(fraction: 1)) }
        #expect(longest == [1, 2, 4, 8, 16, 32, 60, 60].map { .seconds($0) })
    }

    @Test func staysFiniteForever() {
        var backoff = Backoff(first: 0.5, maximum: 8)
        for _ in 0..<1_000 {
            let pause = backoff.next(using: SystemRandomSource())
            #expect(pause >= .milliseconds(250) && pause <= .seconds(8))
        }
    }
}

@Suite struct PollPolicyTests {
    /// Answers after the whole wait, as a server without news does.
    private func succeed(_ policy: inout PollPolicy) -> Int {
        let wait = policy.nextWait
        policy.succeeded(wait: wait, elapsed: .seconds(wait))
        return wait
    }

    private func fail(_ policy: inout PollPolicy) -> Int {
        let wait = policy.nextWait
        policy.failed(wait: wait)
        return wait
    }

    @Test func asksQuicklyFirst() {
        var policy = PollPolicy()
        let waits = (0..<4).map { _ in succeed(&policy) }
        #expect(waits == [0, 25, 25, 25])
        #expect(policy.mode == .long)
    }

    @Test func changesToShortPollsWhenOnlyLongOnesFail() {
        var policy = PollPolicy(failuresBeforeShort: 3)
        for round in 1...3 {
            #expect(policy.mode == .long)
            let probe = succeed(&policy)
            let long = fail(&policy)
            #expect(probe == 0 && long == 25, "\(round)")
        }
        let waits = (0..<3).map { _ in succeed(&policy) }
        #expect(waits == [0, 3, 3])
        #expect(policy.mode == .short)
    }

    @Test func beingOfflineIsNoReasonForShortPolls() {
        var policy = PollPolicy(failuresBeforeShort: 3)
        _ = succeed(&policy)
        // In the subway: the running poll breaks, then nothing works for a long time.
        for _ in 0..<50 { _ = fail(&policy) }
        _ = succeed(&policy)
        #expect(policy.mode == .long)
        #expect(policy.nextWait == 25)
    }

    @Test func aLongPollThatWorksForgetsEarlierFailures() {
        var policy = PollPolicy(failuresBeforeShort: 2)
        for _ in 0..<10 {
            _ = succeed(&policy)  // probe
            _ = fail(&policy)  // long
            _ = succeed(&policy)  // probe
            _ = succeed(&policy)  // long
            #expect(policy.mode == .long)
            policy.probe()
        }
    }

    @Test func anEarlyAnswerProvesNothing() {
        var policy = PollPolicy(failuresBeforeShort: 2)
        for _ in 0..<2 {
            _ = succeed(&policy)
            // News after one second. The connection has not been silent for long.
            policy.succeeded(wait: 25, elapsed: .seconds(1))
            _ = fail(&policy)
        }
        _ = succeed(&policy)
        #expect(policy.mode == .short)
    }

    @Test func triesALongPollAgainFromTimeToTime() {
        var policy = PollPolicy(failuresBeforeShort: 1, shortPollsBeforeRetry: 4)
        _ = succeed(&policy)
        _ = fail(&policy)
        _ = succeed(&policy)
        #expect(policy.mode == .short)
        var waits = (0..<4).map { _ in succeed(&policy) }
        #expect(waits == [3, 3, 3, 3])
        // The attempt fails, so the next one comes after twice as many short polls.
        var attempt = fail(&policy)
        #expect(attempt == 25)
        waits = (0..<9).map { _ in succeed(&policy) }
        #expect(waits == [0, 3, 3, 3, 3, 3, 3, 3, 3])
        // This time it works, and everything is as in the beginning.
        attempt = succeed(&policy)
        #expect(attempt == 25)
        #expect(policy.mode == .long)
        #expect(policy.nextWait == 25)
    }

    @Test func probing() {
        var policy = PollPolicy()
        _ = succeed(&policy)
        #expect(policy.nextWait == 25)
        policy.probe()
        #expect(policy.nextWait == 0)
    }
}

@Suite struct LogReaderTests {
    private let keys = Fixture.keys()

    private func reader(after seq: Int64 = 0) -> LogReader {
        LogReader(member: .a, position: SyncPosition(coupleId: Fixture.coupleId, seq: seq))
    }

    private var ring: KeyRing { KeyRing(current: keys, older: []) }

    private func event(
        _ seq: Int64, _ id: String? = nil, from sender: Member = .b, keys: CoupleKeys = Fixture.keys()
    ) throws -> SealedEvent {
        let id = id ?? "event-\(seq)"
        let box = try keys.seal(CoupleEvent(at: 0, body: .note(id)), id: id, from: sender)
        return SealedEvent(seq: seq, id: id, sender: sender, epoch: keys.epoch, notify: .message, box: box, at: 1_000)
    }

    private func page(_ items: [LogItem], now: Timestamp = 5_000) -> EventsPage {
        EventsPage(items: items, latest: items.map(\.seq).max() ?? 0, stateRev: 0, now: now)
    }

    /// The texts of all events in the updates, own ones in brackets.
    private func texts(_ updates: [SyncUpdate]) -> [String] {
        updates.compactMap { update in
            switch update {
            case .partnerEvent(let event): return event.body.noteText
            case .ownEvent(let event): return event.body.noteText.map { "(\($0))" }
            case .receipt(let receipt): return "receipt \(receipt.eventId)"
            case .unreadable(let item): return "unreadable \(item.position)"
            default: return nil
            }
        }
    }

    @Test func bringsItemsIntoOrder() throws {
        var reader = reader()
        let items: [LogItem] = try [
            .event(event(5)), .event(event(2)), .receipt(Receipt(seq: 4, eventId: "mine", device: .watch, at: 0)),
            .event(event(3, from: .a)), .event(event(1)),
        ]
        let reading = reader.read(page(items), with: ring)
        #expect(texts(reading.updates) == ["event-1", "event-2", "(event-3)", "receipt mine", "event-5"])
        #expect(reader.position.seq == 5)
    }

    @Test func neverRepeatsAnything() throws {
        var reader = reader()
        let first = try page([.event(event(1)), .event(event(2))])
        #expect(reader.read(first, with: ring).updates.count == 2)
        // The same page once more, for example after a lost answer.
        #expect(reader.read(first, with: ring).updates.isEmpty)
        // An older page that was overtaken by a newer one.
        _ = reader.read(try page([.event(event(9))]), with: ring)
        #expect(reader.read(try page([.event(event(4))]), with: ring).updates.isEmpty)
        #expect(reader.position.seq == 9)
        // The same event under a new number.
        #expect(reader.read(try page([.event(event(10, "event-9"))]), with: ring).updates.isEmpty)
        #expect(reader.position.seq == 10)
        // Twice on one page.
        let double = reader.read(try page([.event(event(11)), .event(event(11))]), with: ring)
        #expect(texts(double.updates) == ["event-11"])
    }

    @Test func onlyReceiptsForOwnEventsCount() throws {
        var reader = reader()
        let items: [LogItem] = try [
            .event(event(1, from: .b)), .receipt(Receipt(seq: 2, eventId: "event-1", device: .phone, at: 0)),
            .event(event(3, from: .a)), .receipt(Receipt(seq: 4, eventId: "event-3", device: .phone, at: 0)),
        ]
        #expect(texts(reader.read(page(items), with: ring).updates) == ["event-1", "(event-3)", "receipt event-3"])
    }

    @Test func damagedAndForgedEventsDoNotStopTheRest() throws {
        var tampered = try event(1)
        tampered.box = String(tampered.box.dropLast(8)) + "AAAAAAAA"
        // The server claims that the partner's words are the user's own.
        var wrongSender = try event(2)
        wrongSender.sender = .a
        var movedBox = try event(3)
        movedBox.id = "another-id"
        let otherKeys = try CoupleKeys(rawKey: CoupleKeys.newRawKey(), coupleId: Fixture.coupleId, epoch: 1)
        let wrongKey = try event(4, keys: otherKeys)
        var reader = reader()
        let reading = reader.read(
            page([
                .event(tampered), .event(wrongSender), .event(movedBox), .event(wrongKey),
                .unknown(seq: 5, kind: "reaction"), .event(try event(6)),
            ]), with: ring)
        #expect(texts(reading.updates) == ["unreadable 1", "unreadable 2", "unreadable 3", "unreadable 4", "event-6"])
        for case .unreadable(let item) in reading.updates { #expect(item.reason == .authenticationFailed) }
        #expect(reader.position.seq == 6)
    }

    @Test func waitsForANewerKey() throws {
        var reader = reader()
        let items: [LogItem] = try [
            .event(event(1)), .event(event(2, keys: Fixture.keys(epoch: 2))), .event(event(3)),
        ]
        var reading = reader.read(page(items), with: ring)
        #expect(texts(reading.updates) == ["event-1"])
        #expect(reading.missingEpoch == 2)
        #expect(reader.position.seq == 1)
        // With the new key everything that was left is read, the old key still opens the older entry.
        var ring = ring
        ring.replaceCurrent(with: Fixture.keys(epoch: 2))
        reading = reader.read(page(items), with: ring)
        #expect(texts(reading.updates) == ["event-2", "event-3"])
        #expect(reading.missingEpoch == nil)
    }

    @Test func aLostOlderKeyDoesNotBlock() throws {
        var reader = reader()
        let ring = KeyRing(current: Fixture.keys(epoch: 2), older: [])
        let items: [LogItem] = try [.event(event(1)), .event(event(2, keys: Fixture.keys(epoch: 2)))]
        let reading = reader.read(page(items), with: ring)
        #expect(texts(reading.updates) == ["unreadable 1", "event-2"])
        guard case .unreadable(let item) = reading.updates[0] else {
            Issue.record("Not unreadable")
            return
        }
        #expect(item.reason == .otherEpoch(1))
        #expect(item.source == .event(id: "event-1"))
    }

    @Test func ageIsMeasuredOnTheServerClock() throws {
        var reader = reader()
        let updates = reader.read(try page([.event(event(1))], now: 61_000), with: ring).updates
        guard case .partnerEvent(let received) = updates.first else {
            Issue.record("No event")
            return
        }
        #expect(received.age == 60_000)
        #expect(received.serverTime == 1_000)
        #expect(received.notify == .message)
    }

    @Test func states() throws {
        func state(_ slot: Slot, _ rev: Int64, from sender: Member, _ body: StateBody?) throws -> SealedState {
            SealedState(sender: sender, slot: slot, rev: rev, epoch: 1, at: 7, box: try body.map { try keys.seal($0, from: sender) })
        }
        var reader = reader()
        let mood = StateBody.mood(CurrentMood(mood: .happy, at: 1))
        let profile = StateBody.profile(Profile(name: "x"))
        let page = StatePage(
            rev: 9,
            slots: try [
                state(.location, 9, from: .b, nil), state(.mood, 4, from: .b, mood), state(.profile, 6, from: .a, profile),
            ])
        let updates = reader.read(page, with: ring).updates
        guard case .partnerState(let first) = updates[0], case .ownState(let second) = updates[1],
            case .partnerState(let third) = updates[2]
        else {
            Issue.record("Wrong order or kind")
            return
        }
        #expect(first.body == mood && first.rev == 4 && first.at == 7)
        #expect(second.body == profile)
        #expect(third.slot == .location && third.body == nil)
        #expect(reader.position.stateRev == 9)
        #expect(reader.read(page, with: ring).updates.isEmpty)
    }

    @Test func statesOfANewerKey() throws {
        let newKeys = Fixture.keys(epoch: 2)
        let mood = StateBody.mood(CurrentMood(mood: .happy, at: 1))
        let page = StatePage(
            rev: 8,
            slots: [
                SealedState(sender: .b, slot: .mood, rev: 5, epoch: 1, at: 1, box: try keys.seal(mood, from: .b)),
                SealedState(sender: .a, slot: .mood, rev: 7, epoch: 2, at: 1, box: try newKeys.seal(mood, from: .a)),
                SealedState(sender: .b, slot: .cycle, rev: 8, epoch: 2, at: 1, box: nil),
            ])
        var reader = reader()
        let reading = reader.read(page, with: ring)
        #expect(reading.updates.count == 1)
        #expect(reading.missingEpoch == 2)
        // The next request must return the unread ones again.
        #expect(reader.position.stateRev == 6)
        let rest = reader.read(page, with: KeyRing(current: newKeys, older: [keys]))
        #expect(rest.updates.count == 2)
        #expect(reader.position.stateRev == 8)
    }
}

@Suite struct OutboxTests {
    private func item(_ id: String, _ order: Int64, epoch: Int = 1) throws -> OutboxItem {
        let box = try Fixture.keys(epoch: epoch).seal(CoupleEvent(at: 0, body: .note(id)), id: id, from: .a)
        return OutboxItem(id: id, order: order, epoch: epoch, content: .event(notify: .message, box: box))
    }

    @Test func storedItemsComeFirst() throws {
        var outbox = Outbox()
        let order = outbox.nextOrder(at: 5_000)
        outbox.insert(try item("new", order))
        outbox.merge([try item("second", 200), try item("first", 100)])
        #expect(outbox.items.map(\.id) == ["first", "second", "new"])
    }

    @Test func ordersRiseEvenWhenTheClockIsSetBack() throws {
        var outbox = Outbox()
        #expect(outbox.nextOrder(at: 5_000) == 5_000)
        #expect(outbox.nextOrder(at: 5_000) == 5_001)
        #expect(outbox.nextOrder(at: 100) == 5_002)
        // Also after a restart.
        var restarted = Outbox()
        restarted.merge([try item("old", 9_000)])
        #expect(restarted.nextOrder(at: 100) == 9_001)
    }

    @Test func aNewerVersionReplacesTheWaitingOne() throws {
        var outbox = Outbox()
        let old = try item("x", 1)
        let new = try item("x", 2)
        outbox.insert(old)
        outbox.insert(try item("y", 3))
        outbox.insert(new)
        #expect(outbox.items.map(\.order) == [3, 2])
        // The answer for the old version arrives late and must not remove the new one.
        var isRemoved = outbox.remove(old)
        #expect(!isRemoved)
        #expect(outbox.contains(new))
        isRemoved = outbox.remove(new)
        #expect(isRemoved)
        #expect(!outbox.contains(new))
    }

    @Test func whatTheStoreStillContainsIsNotTakenTwice() throws {
        var outbox = Outbox()
        let sent = try item("sent", 1)
        let replaced = try item("x", 2)
        let current = try item("x", 4)
        for item in [sent, replaced, current] { outbox.insert(item) }
        outbox.remove(sent)
        // The files of the first two are not deleted yet. Two other items come from an extension.
        let foreign = try item("foreign", 3)
        outbox.merge([sent, replaced, current, foreign])
        #expect(outbox.items == [foreign, current])
        let newer = try item("x", 5)
        outbox.merge([newer, foreign])
        #expect(outbox.items == [foreign, newer])
        outbox.remove(newer)
        outbox.merge([current, newer])
        #expect(outbox.items == [foreign])
        #expect(outbox.nextOrder(at: 0) == 6)
    }

    @Test func sealsAgainForANewKey() throws {
        let old = try item("x", 1)
        var ring = KeyRing(current: Fixture.keys(), older: [])
        #expect(old.sealed(for: ring, by: .a) == old)
        ring.replaceCurrent(with: Fixture.keys(epoch: 2))
        let new = try #require(old.sealed(for: ring, by: .a))
        #expect(new.epoch == 2 && new.id == "x" && new.order == 1)
        guard case .event(.message, let box) = new.content else {
            Issue.record("Not an event")
            return
        }
        let event = SealedEvent(seq: 1, id: "x", sender: .a, epoch: 2, notify: .message, box: box, at: 0)
        #expect(try Fixture.keys(epoch: 2).open(event).body == .note("x"))
        // Without the old key there is nothing left to seal.
        let onlyNew = KeyRing(current: Fixture.keys(epoch: 2), older: [])
        #expect(old.sealed(for: onlyNew, by: .a) == nil)
        #expect(!old.isReadable(with: onlyNew, by: .a))
        #expect(old.isReadable(with: ring, by: .a))
        #expect(!old.isReadable(with: ring, by: .b))
    }
}

@Suite struct SyncStoreTests {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("couple-core-tests-\(WireID.uuid())", isDirectory: true)

    private func event(_ id: String, order: Int64) -> OutboxItem {
        OutboxItem(id: id, order: order, epoch: 1, content: .event(notify: .touch, box: "box"), expiresAt: 99)
    }

    private func state(_ sender: Member, _ slot: Slot, _ rev: Int64, box: String? = "box") -> SealedState {
        SealedState(sender: sender, slot: slot, rev: rev, epoch: 1, at: 1, box: box)
    }

    /// Both stores must behave in the same way.
    private func check(_ store: any SyncStore) async throws {
        #expect(try await store.loadPosition() == nil)
        #expect(try await store.loadOutbox().isEmpty)
        #expect(try await store.loadStates().isEmpty)

        try await store.savePosition(SyncPosition(coupleId: "c", seq: 5, stateRev: 9))
        // Something that was overtaken must not turn the position back.
        try await store.savePosition(SyncPosition(coupleId: "c", seq: 7, stateRev: 2))
        #expect(try await store.loadPosition() == SyncPosition(coupleId: "c", seq: 7, stateRev: 9))
        // Another pair starts from the beginning.
        try await store.savePosition(SyncPosition(coupleId: "d", seq: 1, stateRev: 0))
        #expect(try await store.loadPosition() == SyncPosition(coupleId: "d", seq: 1, stateRev: 0))

        let put = OutboxItem(id: "state-mood", order: 3, epoch: 1, content: .putState(slot: .mood, writtenAt: .device(5), box: "b"))
        let delete = OutboxItem(id: "state-mood", order: 4, epoch: 1, content: .deleteState(slot: .mood))
        try await store.saveOutboxItem(event("e1", order: 1))
        try await store.saveOutboxItem(event("e2", order: 2))
        try await store.saveOutboxItem(put)
        try await store.saveOutboxItem(delete)
        // The first version was sent in the meantime. The second one is still waiting.
        try await store.removeOutboxItem(put)
        try await store.removeOutboxItem(event("e1", order: 1))
        try await store.removeOutboxItem(event("never", order: 1))
        let items = try await store.loadOutbox().sorted { $0.order < $1.order }
        #expect(items == [event("e2", order: 2), delete])

        try await store.saveStates([state(.a, .mood, 1), state(.b, .mood, 2), state(.a, .shared, 3)])
        try await store.saveStates([state(.b, .shared, 4), state(.a, .mood, 5, box: nil), state(.b, .cycle, 6, box: nil)])
        let states = try await store.loadStates().sorted { $0.rev < $1.rev }
        #expect(states == [state(.b, .mood, 2), state(.b, .shared, 4)])

        try await store.removeAll()
        #expect(try await store.loadPosition() == nil)
        #expect(try await store.loadOutbox().isEmpty)
        #expect(try await store.loadStates().isEmpty)
        try await store.removeAll()
    }

    @Test func memory() async throws {
        try await check(MemorySyncStore())
    }

    @Test func files() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await check(FileSyncStore(folder: folder))
    }

    @Test func filesSurviveARestartAndAreShared() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = FileSyncStore(folder: folder)
        let notificationExtension = FileSyncStore(folder: folder)
        try await app.savePosition(SyncPosition(coupleId: "c", seq: 5))
        try await notificationExtension.saveOutboxItem(event("e", order: 1))
        #expect(try await notificationExtension.loadPosition()?.seq == 5)
        #expect(await app.loadOutbox() == [event("e", order: 1)])
        #expect(await FileSyncStore(folder: folder).loadOutbox() == [event("e", order: 1)])
    }

    @Test func aDamagedFileDoesNotHideTheOthers() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileSyncStore(folder: folder)
        try await store.saveOutboxItem(event("good", order: 1))
        try await store.savePosition(SyncPosition(coupleId: "c", seq: 5))
        let outbox = folder.appendingPathComponent("outbox")
        try Data("{".utf8).write(to: outbox.appendingPathComponent("bad.json"))
        try Data("x".utf8).write(to: outbox.appendingPathComponent("notes.txt"))
        #expect(await store.loadOutbox() == [event("good", order: 1)])
        // A damaged position is reported, and the next one can be written.
        try Data("{".utf8).write(to: folder.appendingPathComponent("position.json"))
        await #expect(throws: (any Error).self) { try await store.loadPosition() }
        try await store.savePosition(SyncPosition(coupleId: "c", seq: 6))
        #expect(try await store.loadPosition()?.seq == 6)
    }

    @Test func identifiersCannotLeaveTheFolder() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileSyncStore(folder: folder)
        let ids = ["../../escape", "", ".", String(repeating: "a", count: 300), "a/b"]
        for (order, id) in ids.enumerated() { try await store.saveOutboxItem(event(id, order: Int64(order))) }
        #expect(await store.loadOutbox().sorted { $0.order < $1.order }.map(\.id) == ids)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("outbox").path)
        #expect(files.count == ids.count)
        for (order, id) in ids.enumerated() { try await store.removeOutboxItem(event(id, order: Int64(order))) }
        #expect(await store.loadOutbox().isEmpty)
    }

    @Test func nothingReadableOnDisk() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let engine = World().engine(.a, store: FileSyncStore(folder: folder))
        try await engine.send(.note("very private words"))
        try await engine.share(.location(SharedLocation(latitude: 12.345, longitude: 1, accuracy: 1, at: 0)))
        let files = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
        #expect(files.filter { $0.hasSuffix(".json") }.count == 2)
        for file in files where file.hasSuffix(".json") {
            let text = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
            #expect(!text.contains("private") && !text.contains("12.345") && !text.contains("mood"))
        }
    }
}
