import Foundation
import Testing

@testable import CoupleCore

/// Two real engines talk to each other through the server in memory.
@Suite(.timeLimit(.minutes(1))) struct SyncEngineTests {
    // MARK: Events

    @Test func aTouchArrivesAndIsConfirmed() async throws {
        let world = World()
        let a = world.engine(.a)
        let b = world.engine(.b)
        var atA = await Listener(a)
        var atB = await Listener(b)
        await a.start()
        await b.start()

        let touch = EventBody.touch(TouchBody(pattern: try #require(TouchPattern(taps: [0, 180, 900]))))
        let id = try await a.send(touch).id
        let received = try await atB.partnerEvent()
        #expect(received.id == id)
        #expect(received.body == touch)
        #expect(received.notify == .touch)
        #expect(received.sender == .a)

        let receipt = try await atA.receipt()
        #expect(receipt.eventId == id && receipt.device == .phone)
        let sent = SyncUpdate.sent(id: id, seq: received.seq)
        if !atA.seen.contains(sent) { try await atA.wait(for: sent) }

        // And back.
        let answer = try await b.send(.touch(TouchBody(pattern: .single, replyTo: id))).id
        #expect(try await atA.partnerEvent().id == answer)
        await a.stop()
        await b.stop()
    }

    @Test func everythingArrivesInOrderAfterALongAbsence() async throws {
        let world = World()
        let texts = (0..<120).map { "note \($0)" }
        try await world.send(texts.map { .note($0) }, from: .a)

        let store = MemorySyncStore()
        let b = world.engine(.b, store: store)
        var atB = await Listener(b)
        await b.start()
        var received: [ReceivedEvent] = []
        while received.count < texts.count { received.append(try await atB.partnerEvent()) }
        #expect(received.map(\.body.noteText) == texts)
        #expect(received.map(\.seq) == received.map(\.seq).sorted())

        // The next request confirms all of them, exactly once each.
        await world.server.waitUntil { $0.receipts.count == texts.count }
        #expect(Set(await world.server.receipts.map(\.eventId)) == Set(received.map(\.id)))
        await b.stop()

        // After a restart nothing comes twice.
        try await world.send([.note("one more")], from: .a)
        let restarted = world.engine(.b, store: store)
        var again = await Listener(restarted)
        await restarted.start()
        #expect(try await again.partnerEvent().body.noteText == "one more")
        await restarted.stop()
    }

    @Test func ownEventsReachTheOtherOwnDevice() async throws {
        let world = World()
        let phone = world.engine(.a)
        var atPhone = await Listener(phone)
        await phone.start()
        let watch = world.engine(.a, .watch)
        await watch.start()
        let id = try await watch.send(.note("from the wrist")).id
        let own = try await atPhone.ownEvent()
        #expect(own.id == id && own.sender == .a)

        // Only the partner's devices create receipts.
        let partner = world.engine(.b, .watch)
        await partner.start()
        #expect(try await atPhone.receipt().device == .watch)
        #expect(await world.server.receipts.count == 1)
        for engine in [phone, watch, partner] { await engine.stop() }
    }

    @Test func unreadableEntriesDoNotBlockLaterOnes() async throws {
        let world = World()
        let forged = try Fixture.keys().seal(CoupleEvent(at: 0, body: .note("x")), id: "other", from: .b)
        await world.server.insert { seq in
            .event(SealedEvent(seq: seq, id: "forged", sender: .b, epoch: 1, notify: .message, box: forged, at: 0))
        }
        await world.server.insert { .unknown(seq: $0, kind: "reaction") }
        try await world.send([.note("genuine")], from: .b)

        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        #expect(try await atA.partnerEvent().body.noteText == "genuine")
        #expect(
            atA.content.first
                == .unreadable(
                    UnreadableItem(
                        source: .event(id: "forged"), sender: .b, position: 1, reason: .authenticationFailed)))
        await a.stop()
    }

    @Test func whatCannotBeEncryptedIsNotQueued() async throws {
        let engine = World().engine(.a)
        await #expect(throws: SendError.unusable(.unreadableContent)) {
            try await engine.send(.unknown(type: "card"))
        }
        // A drawing that nobody has simplified.
        let points = (0..<10_000).map { Doodle.Point(x: 500, y: 500, time: Milliseconds($0)) }
        let drawing = Doodle(aspectRatio: 1_000, strokes: [.init(color: .red, width: 6, points: points)])
        await #expect(throws: SendError.unusable(.tooLarge)) { try await engine.send(.doodle(drawing)) }
        #expect(await engine.unsentCount == 0)
    }

    // MARK: State

    @Test func stateValuesReachEveryDevice() async throws {
        let world = World()
        let a = world.engine(.a)
        let watch = world.engine(.a, .watch)
        let b = world.engine(.b)
        var atWatch = await Listener(watch)
        var atB = await Listener(b)
        for engine in [a, watch, b] { await engine.start() }

        let mood = StateBody.mood(CurrentMood(mood: .excited, at: 5))
        try await a.share(mood)
        let received = try await atB.partnerState()
        #expect(received.body == mood && received.slot == .mood && received.sender == .a)
        #expect(try await atWatch.ownState().body == mood)

        // Having no mood any more removes it from the partner's screen.
        await a.removeState(.mood)
        let removed = try await atB.partnerState()
        #expect(removed.slot == .mood && removed.body == nil)
        for engine in [a, watch, b] { await engine.stop() }
    }

    @Test func onlyTheNewestWaitingValueIsSent() async throws {
        let world = World()
        let a = world.engine(.a)
        let profiles = (1...5).map { StateBody.profile(Profile(name: "\($0)")) }
        for profile in profiles { try await a.share(profile) }
        try await a.share(.mood(CurrentMood(mood: .calm, at: 1)))
        #expect(await a.unsentCount == 2)
        #expect(await a.flush() == 0)
        #expect(await world.server.requests("PUT /v1/state/profile").count == 1)
        #expect(try await world.state(.profile, of: .a) == profiles.last)
    }

    @Test func aValueThatWasRemovedInTimeNeverLeavesTheDevice() async throws {
        let world = World()
        let a = world.engine(.a)
        try await a.share(.mood(CurrentMood(mood: .sad, at: 1)))
        await a.removeState(.mood)
        #expect(await a.flush() == 0)
        #expect(await world.server.requests("PUT").isEmpty)
        #expect(await world.server.requests("DELETE /v1/state/mood").count == 1)
    }

    /// The time of a deletion is the time of the decision, not of the moment when it reaches the server.
    @Test func aDeletionNeverRemovesSomethingNewer() async throws {
        let world = World()
        let phone = world.engine(.a)
        let watch = world.engine(.a, .watch)
        try await phone.share(.mood(CurrentMood(mood: .sad, at: 1)))
        #expect(await phone.flush() == 0)
        await phone.removeState(.mood)
        // The phone has no network. Meanwhile there is a new mood on the watch.
        world.advance(by: .seconds(10))
        let mood = StateBody.mood(CurrentMood(mood: .happy, at: 2))
        try await watch.share(mood)
        #expect(await watch.flush() == 0)
        #expect(await phone.flush() == 0)
        #expect(await world.server.requests("DELETE").count == 1)
        #expect(try await world.state(.mood, of: .a) == mood)
    }

    @Test func sharingAgainWhileTheDeletionIsOnItsWay() async throws {
        let world = World()
        let a = world.engine(.a)
        try await a.share(.mood(CurrentMood(mood: .calm, at: 1)))
        #expect(await a.flush() == 0)

        await world.server.fail("DELETE", .delayed)
        await a.removeState(.mood)
        async let unsent = a.flush()
        await world.server.waitUntil { !$0.requests("DELETE").isEmpty }
        // There is a new mood three seconds before the server gets to know about the deletion.
        let again = StateBody.mood(CurrentMood(mood: .happy, at: 2))
        try await a.share(again)
        world.advance(by: .seconds(3))
        await world.server.release()
        #expect(await unsent == 0)
        #expect(try await world.state(.mood, of: .a) == again)
    }

    @Test func nothingToDeleteIsAsGoodAsDeleted() async throws {
        let world = World()
        await world.server.fail("DELETE", .status(404, code: "not_found"))
        let a = world.engine(.a)
        await a.removeState(.mood)
        #expect(await a.flush() == 0)
    }

    @Test func knownStatesAreThereRightAfterARestart() async throws {
        let world = World()
        try await world.share([.mood(CurrentMood(mood: .happy, at: 1)), .profile(Profile(name: "Kiwi"))], from: .b)
        let store = MemorySyncStore()
        let first = world.engine(.a, store: store)
        var listener = await Listener(first)
        await first.start()
        _ = try await listener.partnerState()
        _ = try await listener.partnerState()
        await first.stop()

        // Without any network: the engine is not even started.
        let count = await world.server.requests.count
        let second = world.engine(.a, store: store)
        var again = await Listener(second)
        _ = await second.unsentCount
        #expect(try await again.partnerState().body == .mood(CurrentMood(mood: .happy, at: 1)))
        #expect(try await again.partnerState().body == .profile(Profile(name: "Kiwi")))
        #expect(await world.server.requests.count == count)
    }

    // MARK: Outbox

    @Test func aFullOutboxSurvivesARestart() async throws {
        let world = World()
        let store = MemorySyncStore()
        let before = world.engine(.a, store: store)
        var ids: [String] = []
        for index in 0..<30 { ids.append(try await before.send(.note("note \(index)")).id) }
        try await before.share(.mood(CurrentMood(mood: .calm, at: 1)))
        #expect(await world.server.requests.isEmpty)

        // The app was terminated. A new process finds everything in the store.
        let after = world.engine(.a, store: store)
        var listener = await Listener(after)
        #expect(await after.unsentCount == 31)
        await after.start()
        for id in ids { #expect(try await listener.sentId() == id) }
        #expect(await world.server.events.map(\.id) == ids)
        await world.server.waitUntil { $0.states.count == 1 }
        #expect(await world.server.requests("POST /v1/events").count == 30)
        while await !store.loadOutbox().isEmpty { await Task.yield() }
        await after.stop()

        let b = world.engine(.b)
        let result = try await b.catchUp()
        #expect(result.partnerEvents.map(\.body.noteText) == (0..<30).map { "note \($0)" })
        #expect(await world.engine(.a, store: store).unsentCount == 0)
    }

    @Test func aLostAnswerDoesNotDuplicateTheEvent() async throws {
        let world = World()
        await world.server.fail("POST /v1/events", .lostAnswer, times: 3)
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        let id = try await a.send(.note("once")).id
        try await atA.wait(for: .sent(id: id, seq: 1))
        #expect(await world.server.requests("POST /v1/events").count == 4)
        #expect(await world.server.events.map(\.id) == [id])
        // Every attempt was exactly the same.
        #expect(Set(await world.server.requests("POST /v1/events").map(\.body)).count == 1)
        await a.stop()
    }

    @Test func aRestartAfterALostAnswerDoesNotDuplicateEither() async throws {
        let world = World(holdsSleeps: true)
        let store = MemorySyncStore()
        await world.server.fail("POST /v1/events", .lostAnswer)
        let before = world.engine(.a, store: store)
        let id = try await before.send(.note("once")).id
        #expect(await before.flush() == 1)
        let after = world.engine(.a, store: store)
        #expect(await after.flush() == 0)
        #expect(await world.server.events.map(\.id) == [id])
    }

    @Test func whatAnExtensionCouldNotSendIsSentByTheApp() async throws {
        let world = World()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("couple-core-\(WireID.uuid())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = world.engine(.a, store: FileSyncStore(folder: folder))
        var atApp = await Listener(app)
        await app.start()
        try await atApp.wait(for: .status(.online(.long)))
        await app.stop()

        // A button in a widget runs in another process, and there is no network at this moment.
        func press(_ text: String) async throws -> String {
            let widget = SyncEngine(
                api: CoupleAPI(
                    baseURL: URL(string: "https://example.invalid")!, transport: ScriptedTransport([.noConnection()]),
                    token: Fixture.token(.a)),
                member: .a, keys: Fixture.keys(), store: FileSyncStore(folder: folder), clock: world.clock,
                random: FixedRandomSource())
            let id = try await widget.send(.note(text)).id
            #expect(await widget.flush() == 1)
            return id
        }
        // The app process was only asleep and has read the store long ago.
        let first = try await press("one")
        await app.start()
        #expect(try await atApp.sentId() == first)
        await app.stop()

        // The same during a background refresh, and in the middle of the action when the app is open.
        let second = try await press("two")
        #expect(try await app.catchUp().unsentCount == 0)
        let third = try await press("three")
        #expect(await app.flush() == 0)
        await app.start()
        let fourth = try await press("four")
        await app.wake()
        await world.server.waitUntil { $0.events.count == 4 }
        #expect(await world.server.events.map(\.id) == [first, second, third, fourth])
        while await !FileSyncStore(folder: folder).loadOutbox().isEmpty { await Task.yield() }
        await app.stop()
    }

    @Test func aRejectedEventDoesNotBlockTheNextOne() async throws {
        let world = World()
        await world.server.fail("POST /v1/events", .status(413, code: "too_large"))
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        let first = try await a.send(.note("too much")).id
        let second = try await a.send(.note("fine")).id
        try await atA.wait(for: .notSent(id: first, reason: .rejected(.tooLarge)))
        try await atA.wait(for: .sent(id: second, seq: 1))
        #expect(await a.unsentCount == 0)
        await a.stop()
    }

    @Test func anInvitationExpiresButOtherThingsDoNot() async throws {
        let world = World()
        let a = world.engine(.a)
        var atA = await Listener(a)
        let invitation = try await a.send(.live(LiveInvitation(kind: .heart))).id
        let short = try await a.send(.touch(TouchBody(pattern: .single)), validity: .seconds(600)).id
        let note = try await a.send(.note("later")).id
        world.clock.advance(by: .seconds(120))
        #expect(await a.flush() == 0)
        try await atA.wait(for: .notSent(id: invitation, reason: .expired))
        #expect(await world.server.events.map(\.id) == [short, note])
    }

    @Test func theCallerMayChooseTheIdAndTheAnnouncement() async throws {
        let world = World()
        let a = world.engine(.a)
        let id = try await a.send(.note("quiet"), notify: .silent, id: "11111111-2222-4333-8444-555555555555").id
        // The same intent runs twice.
        _ = try await a.send(.note("quiet"), notify: .silent, id: id)
        #expect(await a.flush() == 0)
        #expect(await world.server.events.map(\.notify) == [.silent])
    }

    @Test func manyThingsAtOnce() async throws {
        let world = World()
        let a = world.engine(.a)
        let b = world.engine(.b)
        var atB = await Listener(b)
        await a.start()
        await b.start()
        await world.server.fail("POST /v1/events", .lostAnswer, times: 5)
        await world.server.fail("GET /v1/events", .lostRequest, times: 5)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<40 { group.addTask { try await a.send(.note("\(index)")) } }
            group.addTask { await a.flush() }
            group.addTask { await a.wake() }
            group.addTask { await b.wake() }
            try await group.waitForAll()
        }
        var texts: Set<String> = []
        for _ in 0..<40 { texts.insert(try #require(try await atB.partnerEvent().body.noteText)) }
        #expect(texts == Set((0..<40).map { "\($0)" }))
        #expect(await world.server.events.count == 40)
        await a.stop()
        await b.stop()
    }

    // MARK: Clocks

    @Test func aServerClockAheadOfTheDevice() async throws {
        let world = World()
        // The device is one hour behind the server.
        let slow = TestClock(now: world.server.clock.now() - 3_600_000)
        let a = world.engine(.a, clock: slow)
        // Its first state value is written before anything is known about the time on the server.
        try await a.share(.mood(CurrentMood(mood: .calm, at: 1)))
        #expect(await a.flush() == 0)
        let now = world.server.clock.now()
        #expect(await world.server.states["a-mood"]?.at == now)
        #expect(await a.serverClock.offset == 3_600_000)

        // From now on events carry the time on the server as well.
        _ = try await a.send(.note("hello"))
        #expect(await a.flush() == 0)
        let result = try await world.engine(.b).catchUp()
        let event = try #require(result.partnerEvents.first)
        #expect(event.content.at == now)
        #expect(event.age == 0)
    }

    @Test func aDeviceClockAheadDoesNotBlockThePartner() async throws {
        let world = World()
        let fast = TestClock(now: world.server.clock.now() + 86_400_000)
        let a = world.engine(.a, clock: fast)
        try await a.share(.shared(SharedDates(since: CalendarDay("2024-05-20"))))
        #expect(await a.flush() == 0)
        // The partner corrects the date a moment later. The server must not take that for an older version.
        world.server.clock.advance(by: .seconds(1))
        let slow = TestClock(now: world.server.clock.now() - 5_000)
        let b = world.engine(.b, clock: slow)
        let corrected = StateBody.shared(SharedDates(since: CalendarDay("2024-05-21")))
        try await b.share(corrected)
        #expect(await b.flush() == 0)
        let state = try #require(await world.server.states["shared"])
        #expect(state.sender == .b)
        #expect(try Fixture.keys().open(state) == corrected)
    }

    @Test func laterValuesOfOneDeviceAlwaysWin() async throws {
        let world = World()
        let a = world.engine(.a)
        // Both within the same millisecond.
        for mood in [Mood.calm, .happy] {
            try await a.share(.mood(CurrentMood(mood: mood, at: 1)))
            #expect(await a.flush() == 0)
        }
        let state = try #require(await world.server.states["a-mood"])
        #expect(try Fixture.keys().open(state) == .mood(CurrentMood(mood: .happy, at: 1)))
    }

    // MARK: Failures

    @Test func pausesGrowWhileTheServerCannotBeReached() async throws {
        let world = World()
        await world.server.fail("GET /v1/events", .lostRequest, times: 8)
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        try await atA.wait(for: .status(.online(.long)))
        #expect(world.clock.sleeps == [0.5, 1, 2, 4, 8, 16, 30, 30].map { .milliseconds(Int($0 * 1_000)) })
        let offline = atA.seen.filter { if case .status(.offline) = $0 { true } else { false } }
        #expect(offline.count == 8)
        #expect(offline.first == .status(.offline(nextAttempt: 1_798_214_500_500)))
        await a.stop()
        #expect(await a.status == .stopped)
    }

    @Test func retryAfterIsHonoured() async throws {
        let world = World()
        await world.server.fail("POST /v1/events", .status(429, code: "rate_limited", headers: ["Retry-After": "17"]))
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        let id = try await a.send(.note("patience")).id
        try await atA.wait(for: .sent(id: id, seq: 1))
        #expect(world.clock.sleeps.contains(.seconds(17)))
        await a.stop()
    }

    @Test func aRevokedDeviceStops() async throws {
        let world = World()
        let store = MemorySyncStore()
        await world.server.fail("GET /v1/events", .status(401, code: "unauthorized"))
        let a = world.engine(.a, store: store)
        var atA = await Listener(a)
        await a.start()
        try await atA.wait(for: .status(.needsPairing))
        let count = await world.server.requests.count
        // What was not sent yet waits for the new pairing.
        try await a.send(.note("later"))
        await a.wake()
        #expect(await a.unsentCount == 1)
        #expect(await store.loadOutbox().count == 1)
        #expect(await world.server.requests.count == count)
        #expect(await a.status == .needsPairing)
    }

    @Test func theEndOfThePairEmptiesTheStore() async throws {
        let world = World()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("couple-core-\(WireID.uuid())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileSyncStore(folder: folder)
        try await world.send([.note("x")], from: .b)
        try await world.share([.mood(CurrentMood(mood: .sad, at: 1))], from: .b)
        let a = world.engine(.a, store: store)
        var atA = await Listener(a)
        await a.start()
        _ = try await atA.partnerEvent()
        await world.server.deleteCouple()
        try await atA.wait(for: .unpaired)
        #expect(await a.status == .stopped)
        // Something that was just being written is removed a moment later.
        while FileManager.default.fileExists(atPath: folder.path) { await Task.yield() }

        // Nothing that happens afterwards leaves a trace.
        await a.start()
        _ = try await a.send(.note("too late"))
        try await a.share(.mood(CurrentMood(mood: .calm, at: 1)))
        #expect(await a.flush() == 0)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(await world.server.requests("POST /v1/events").count == 1)
        #expect(await world.server.requests("PUT").count == 1)
    }

    @Test func aProxyThatSaysGoneDeletesNothing() async throws {
        let world = World()
        await world.server.fail("GET /v1/events", .status(410), times: 2)
        try await world.send([.note("still here")], from: .b)
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        #expect(try await atA.partnerEvent().body.noteText == "still here")
        #expect(!atA.seen.contains(.unpaired))
        await a.stop()
    }

    @Test func aBrokenStoreIsReportedButStopsNothing() async throws {
        let world = World()
        try await world.send([.note("one")], from: .b)
        let a = world.engine(.a, store: BrokenStore())
        var atA = await Listener(a)
        await a.start()
        #expect(try await atA.partnerEvent().body.noteText == "one")
        let id = try await a.send(.note("two")).id
        #expect(try await atA.sentId() == id)
        #expect(atA.seen.contains { if case .storageFailed = $0 { true } else { false } })
        await a.stop()
    }

    // MARK: Pauses

    @Test func wakingTriesAgainAtOnce() async throws {
        let world = World(holdsSleeps: true)
        await world.server.fail("GET /v1/events", .lostRequest)
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        try await atA.offline()
        await a.wake()
        try await atA.wait(for: .status(.online(.long)))
        // It also asks again when nothing was wrong: the old request may be dead without anyone noticing.
        await world.server.waitUntil { $0.requests("GET /v1/events").count == 3 }
        await a.wake()
        await world.server.waitUntil { $0.requests("GET /v1/events").count == 5 }
        #expect(await world.server.requests("GET /v1/events").map { $0.query["wait"] } == ["0", "0", "25", "0", "25"])
        await a.stop()
    }

    @Test func aWorkingConnectionEndsThePausesOfOthers() async throws {
        let world = World(holdsSleeps: true)
        await world.server.fail("POST /v1/events", .lostRequest)
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        try await atA.wait(for: .status(.online(.long)))
        let id = try await a.send(.note("unlucky")).id
        await world.server.waitUntil { $0.requests("POST /v1/events").count == 1 }
        while world.clock.sleeps.isEmpty { await Task.yield() }
        #expect(await world.server.events.isEmpty)
        // The partner's event proves that the network is back, so the sender does not wait any longer.
        try await world.send([.note("hello")], from: .b)
        #expect(try await atA.sentId() == id)
        await a.stop()
    }

    @Test func stoppingAndStarting() async throws {
        let world = World()
        let a = world.engine(.a)
        var atA = await Listener(a)
        #expect(await a.status == .stopped)
        await a.start()
        try await atA.wait(for: .status(.online(.long)))
        await a.stop()
        try await atA.wait(for: .status(.stopped))
        try await world.send([.note("while away")], from: .b)
        let id = try await a.send(.note("also while away")).id
        #expect(await world.server.events.count == 1)
        await a.start()
        #expect(try await atA.partnerEvent().body.noteText == "while away")
        await world.server.waitUntil { $0.events.count == 2 }
        #expect(await world.server.events.last?.id == id)
        await a.stop()
    }

    @Test func updatesAreKeptWhileNobodyListens() async throws {
        let world = World()
        try await world.send([.note("one"), .note("two")], from: .b)
        let a = world.engine(.a)
        await a.start()
        await world.server.waitUntil { $0.receipts.count == 2 }
        var late = await Listener(a)
        #expect(try await late.partnerEvent().body.noteText == "one")
        #expect(try await late.partnerEvent().body.noteText == "two")
        // Two listeners get the same.
        var second = await Listener(a)
        try await world.send([.note("three")], from: .b)
        #expect(try await late.partnerEvent().body.noteText == "three")
        #expect(try await second.partnerEvent().body.noteText == "three")
        await a.stop()
    }

    // MARK: Keys

    @Test func aNewPairingNeedsTheNewKeyFirst() async throws {
        let world = World()
        let newKeys = Fixture.keys(epoch: 2)
        try await world.send([.note("old key")], from: .b)
        await world.server.beginEpoch(2)
        try await world.send([.note("new key")], from: .b, keys: newKeys)
        try await world.share([.mood(CurrentMood(mood: .happy, at: 1))], from: .b, keys: newKeys)

        // A watch that was not reachable during the pairing.
        let watch = world.engine(.a, .watch)
        var listener = await Listener(watch)
        await watch.start()
        #expect(try await listener.partnerEvent().body.noteText == "old key")
        try await listener.wait(for: .status(.needsKey(epoch: 2)))
        #expect(await watch.missingEpoch == 2)
        let id = try await watch.send(.note("from the watch")).id
        #expect(await world.server.events.count == 2)

        await watch.update(keys: newKeys)
        #expect(await watch.missingEpoch == nil)
        #expect(try await listener.partnerEvent().body.noteText == "new key")
        await world.server.waitUntil { $0.events.count == 3 }
        let event = try #require(await world.server.events.last)
        #expect(event.id == id && event.epoch == 2)
        #expect(try newKeys.open(event).body == .note("from the watch"))
        if !listener.seen.contains(where: { if case .partnerState = $0 { true } else { false } }) {
            #expect(try await listener.partnerState().slot == .mood)
        }
        await watch.stop()
    }

    @Test func sendingWithAnOldKeyLosesNothing() async throws {
        let world = World()
        await world.server.beginEpoch(2)
        let a = world.engine(.a)
        let event = try await a.send(.note("sealed with the old key")).id
        let mood = StateBody.mood(CurrentMood(mood: .calm, at: 1))
        try await a.share(mood)
        #expect(await a.flush() == 2)
        #expect(await a.missingEpoch == 2)
        // One refusal is enough to know. Nothing else was tried.
        #expect(await world.server.requests("POST").count == 1)
        #expect(await world.server.requests("PUT").isEmpty)
        await a.update(keys: Fixture.keys(epoch: 2))
        #expect(await a.flush() == 0)
        #expect(await world.server.events.map(\.id) == [event])
        #expect(await world.server.events.map(\.epoch) == [2])
        #expect(try await world.state(.mood, of: .a, keys: Fixture.keys(epoch: 2)) == mood)
    }

    @Test func aRunningEngineWaitsForTheNewKey() async throws {
        let world = World()
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        try await atA.wait(for: .status(.online(.long)))
        await world.server.beginEpoch(2)
        let id = try await a.send(.note("sealed with the old key")).id
        try await atA.wait(for: .status(.needsKey(epoch: 2)))
        #expect(await a.unsentCount == 1)
        // Another pairing in the meantime: this key is not the newest one either.
        await world.server.beginEpoch(3)
        await a.update(keys: Fixture.keys(epoch: 2))
        try await atA.wait(for: .status(.needsKey(epoch: 3)))
        await a.update(keys: Fixture.keys(epoch: 3))
        #expect(try await atA.sentId() == id)
        #expect(await world.server.events.map(\.epoch) == [3])
        await a.stop()
    }

    /// Two pairings were missed. A late refusal only tells about the first of them.
    @Test func theNewestMissingKeyCounts() async throws {
        let world = World()
        let a = world.engine(.a)
        var atA = await Listener(a)
        await world.server.fail("POST /v1/events", .delayed)
        try await a.send(.note("on its way"))
        async let unsent = a.flush()
        await world.server.waitUntil { !$0.requests("POST /v1/events").isEmpty }
        await world.server.beginEpoch(3)
        try await world.send([.note("newest key")], from: .b, keys: Fixture.keys(epoch: 3))
        await world.server.fail("POST /v1/events", .delayed)
        await a.start()
        try await atA.wait(for: .status(.needsKey(epoch: 3)))
        await world.server.release()
        #expect(await unsent == 1)
        #expect(await a.status == .needsKey(epoch: 3))
        await a.stop()
    }

    /// A lost answer, and then a new pairing: the event is there already, whatever its epoch is.
    @Test func anEventThatHasArrivedNeedsNoNewKey() async throws {
        let world = World()
        await world.server.fail("POST /v1/events", .lostAnswer)
        let a = world.engine(.a)
        let id = try await a.send(.note("just in time")).id
        #expect(await a.flush() == 1)
        await world.server.beginEpoch(2)
        #expect(await a.flush() == 0)
        #expect(await a.missingEpoch == nil)
        #expect(await world.server.events.map(\.id) == [id])
    }

    @Test func theNewPhoneOfThePartnerCanReadWhatWasSharedBefore() async throws {
        let world = World()
        let newKeys = Fixture.keys(epoch: 2)
        let profile = StateBody.profile(Profile(name: "Kiwi"))
        let dates = StateBody.shared(SharedDates(since: CalendarDay("2024-05-20")))
        try await world.share([.mood(CurrentMood(mood: .calm, at: 1)), dates], from: .b)
        let a = world.engine(.a)
        await a.start()
        try await a.share(profile)
        await world.server.waitUntil { $0.states.count == 3 }
        let before = await world.server.states

        // The partner pairs a new phone, which has never seen the old key.
        await world.server.beginEpoch(2)
        world.advance(by: .seconds(60))
        await a.update(keys: newKeys)
        await world.server.waitUntil { $0.states.values.filter { $0.epoch == 2 }.count == 2 }
        let result = try await world.engine(.b, keys: newKeys).catchUp()
        let bodies = result.updates.compactMap { update -> StateBody? in
            switch update {
            case .partnerState(let state), .ownState(let state): state.body
            default: nil
            }
        }
        #expect(bodies.count == 2 && bodies.contains(profile) && bodies.contains(dates))
        // The values are as old as they were, and the partner's own ones are left alone.
        let after = await world.server.states
        for key in ["a-profile", "shared"] { #expect(after[key]?.at == before[key]?.at) }
        #expect(after["b-mood"] == before["b-mood"])
        await a.stop()
    }

    @Test func renewingNeverReplacesSomethingNewer() async throws {
        let world = World()
        let store = MemorySyncStore()
        let newKeys = Fixture.keys(epoch: 2)
        let before = world.engine(.a, store: store)
        try await before.share(.shared(SharedDates(since: CalendarDay("2024-05-20"))))
        for _ in 0..<2 { _ = try await before.catchUp() }
        #expect(await store.loadStates().count == 1)

        await world.server.beginEpoch(2)
        world.advance(by: .seconds(60))
        let corrected = StateBody.shared(SharedDates(since: CalendarDay("2024-05-21")))
        try await world.share([corrected], from: .b, keys: newKeys)

        // Looking alone sends nothing.
        _ = try await world.engine(.a, keys: newKeys, olderKeys: [Fixture.keys()], store: store).catchUp(.peek)
        #expect(await world.server.requests("PUT").count == 2)
        // This one has not heard of the new date yet, and seals the old one again.
        let after = world.engine(.a, keys: newKeys, olderKeys: [Fixture.keys()], store: store)
        #expect(await after.unsentCount == 0)
        #expect(await after.flush() == 0)
        #expect(await world.server.requests("PUT").count == 3)
        #expect(try await world.state(.shared, of: .a, keys: newKeys) == corrected)
    }

    @Test func aNewPhoneReadsTheOlderHistoryWithOlderKeys() async throws {
        let world = World()
        try await world.send([.note("first")], from: .b)
        await world.server.beginEpoch(2)
        try await world.send([.note("second")], from: .b, keys: Fixture.keys(epoch: 2))
        let knowing = world.engine(.a, keys: Fixture.keys(epoch: 2), olderKeys: [Fixture.keys()])
        #expect(try await knowing.catchUp(.peek).partnerEvents.map(\.body.noteText) == ["first", "second"])
        let unknowing = world.engine(.a, keys: Fixture.keys(epoch: 2))
        #expect(try await unknowing.catchUp(.peek).partnerEvents.map(\.body.noteText) == ["second"])
    }

    // MARK: Storage

    @Test func whatBelongsToAnEarlierPairIsForgotten() async throws {
        let world = World()
        let oldKeys = try CoupleKeys(rawKey: CoupleKeys.newRawKey(), coupleId: WireID.session(), epoch: 1)
        let box = try oldKeys.seal(CoupleEvent(at: 0, body: .note("old")), id: "old", from: .a)
        let store = MemorySyncStore(
            position: SyncPosition(coupleId: oldKeys.coupleId, seq: 999, stateRev: 999),
            outbox: [OutboxItem(id: "old", order: 1, epoch: 1, content: .event(notify: .message, box: box))])
        try await world.send([.note("new pair")], from: .b)
        let a = world.engine(.a, store: store)
        #expect(await a.unsentCount == 0)
        // Looking alone must not change anything: an extension may be the first to notice.
        _ = try await a.catchUp(.peek)
        #expect(await store.loadPosition()?.seq == 999)
        let result = try await a.catchUp()
        #expect(result.partnerEvents.map(\.body.noteText) == ["new pair"])
        #expect(await store.loadPosition() == SyncPosition(coupleId: Fixture.coupleId, seq: 1))
        #expect(await store.loadOutbox().isEmpty)
    }

    @Test func aCrashBeforeSavingLosesNothing() async throws {
        let world = World()
        try await world.send([.note("one"), .note("two"), .note("three")], from: .b)
        let store = MemorySyncStore()
        #expect(try await world.engine(.a, store: store).catchUp().partnerEvents.count == 3)
        // The app has only saved the first one in its own history.
        let after = world.engine(.a, store: store, resumingAfter: 1)
        #expect(try await after.catchUp().partnerEvents.map(\.body.noteText) == ["two", "three"])
    }
}

/// A store on a full disk.
private struct BrokenStore: SyncStore {
    struct DiskFull: Error {}

    func loadPosition() async throws -> SyncPosition? { throw DiskFull() }
    func savePosition(_ position: SyncPosition) async throws { throw DiskFull() }
    func loadOutbox() async throws -> [OutboxItem] { throw DiskFull() }
    func saveOutboxItem(_ item: OutboxItem) async throws { throw DiskFull() }
    func removeOutboxItem(_ item: OutboxItem) async throws { throw DiskFull() }
    func loadStates() async throws -> [SealedState] { throw DiskFull() }
    func saveStates(_ states: [SealedState]) async throws { throw DiskFull() }
    func removeAll() async throws { throw DiskFull() }
}

// MARK: - One pass

@Suite(.timeLimit(.minutes(1))) struct CatchUpTests {
    @Test func commitTakesEverythingInAndSends() async throws {
        let world = World()
        try await world.send((0..<70).map { .note("\($0)") }, from: .b)
        try await world.share([.mood(CurrentMood(mood: .happy, at: 1))], from: .b)
        let store = MemorySyncStore()
        let a = world.engine(.a, store: store)
        var listener = await Listener(a)
        _ = try await a.send(.note("waiting"))

        let result = try await a.catchUp()
        #expect(result.partnerEvents.map(\.body.noteText) == (0..<70).map { "\($0)" })
        #expect(result.updates.contains { if case .partnerState = $0 { true } else { false } })
        #expect(result.isComplete)
        #expect(result.unsentCount == 0)
        #expect(await world.server.events.count == 71)
        #expect(await a.status == .stopped)
        // The app sees the same through its usual stream.
        #expect(try await listener.partnerEvent().body.noteText == "0")
        // No request waited: background time is short.
        #expect(await world.server.requests("GET /v1/events").allSatisfy { $0.query["wait"] == "0" })

        let second = try await a.catchUp()
        #expect(second.partnerEvents.isEmpty && second.isComplete)
    }

    @Test func peekChangesNothing() async throws {
        let world = World()
        let store = MemorySyncStore()
        let app = world.engine(.a, store: store)
        try await world.send([.note("before")], from: .b)
        _ = try await app.catchUp()
        try await world.send([.note("one"), .note("two")], from: .b)
        try await world.share([.mood(CurrentMood(mood: .happy, at: 1))], from: .b)
        _ = try await app.send(.note("waiting"))

        let position = await store.loadPosition()
        let peeking = world.engine(.a, store: store)
        for _ in 0..<2 {
            let result = try await peeking.catchUp(.peek)
            #expect(result.partnerEvents.map(\.body.noteText) == ["one", "two"])
            #expect(result.updates.filter { if case .partnerState = $0 { true } else { false } }.count == 1)
            #expect(result.unsentCount == 1)
        }
        #expect(await store.loadPosition() == position)
        #expect(await store.loadOutbox().count == 1)
        #expect(await store.loadStates().isEmpty)
        #expect(await world.server.requests("POST /v1/events").count == 3)
        // Looking is not receiving, and it is not an open app either.
        #expect(await world.server.receipts.isEmpty)
        let requests = await world.server.requests("GET /v1/events")
        #expect(requests.map { $0.query["peek"] } == [nil, "1", "1"])
        // The app still gets everything itself.
        #expect(try await app.catchUp().partnerEvents.count == 2)
    }

    @Test func tooMuchForOnePass() async throws {
        let world = World()
        try await world.send((0..<25).map { .note("\($0)") }, from: .b)
        var settings = SyncEngine.Settings()
        settings.pageLimit = 5
        settings.pagesPerCatchUp = 3
        let a = world.engine(.a, settings: settings)
        let first = try await a.catchUp()
        #expect(first.partnerEvents.count == 15)
        #expect(!first.isComplete)
        let second = try await a.catchUp()
        #expect(second.partnerEvents.count == 10)
        #expect(second.partnerEvents.last?.body.noteText == "24")
    }

    @Test func anInterruptedPassReturnsWhatItHas() async throws {
        let world = World()
        try await world.send((0..<12).map { .note("\($0)") }, from: .b)
        var settings = SyncEngine.Settings()
        settings.pageLimit = 5
        for mode in [CatchUpMode.peek, .commit] {
            await world.server.fail("GET /v1/events?after=10", .lostRequest)
            let a = world.engine(.a, settings: settings)
            let first = try await a.catchUp(mode)
            #expect(first.partnerEvents.map(\.seq) == Array(1...10))
            #expect(!first.isComplete)
            guard mode == .commit else { continue }
            // Those ten do not come again.
            let second = try await a.catchUp(mode)
            #expect(second.partnerEvents.map(\.seq) == [11, 12])
            #expect(second.isComplete)
        }
    }

    @Test func errorsAreThrown() async throws {
        let world = World()
        let a = world.engine(.a)
        await world.server.fail("GET /v1/events", .lostRequest)
        await #expect(throws: APIError.network("ConnectionLost")) { try await a.catchUp() }
        await world.server.fail("GET /v1/events", .status(401, code: "unauthorized"))
        await #expect(throws: APIError.unauthorized) { try await a.catchUp(.peek) }
        #expect(await a.status == .stopped)
        await world.server.deleteCouple()
        // An extension reports the end of the pair, but leaves the clean-up to the app.
        await #expect(throws: APIError.unpaired) { try await a.catchUp(.peek) }
        await #expect(throws: APIError.unpaired) { try await a.catchUp() }
        var listener = await Listener(a)
        try await listener.wait(for: .unpaired)
    }

    @Test func aMissingKeyEndsThePass() async throws {
        let world = World()
        try await world.send([.note("old")], from: .b)
        await world.server.beginEpoch(2)
        try await world.send([.note("new")], from: .b, keys: Fixture.keys(epoch: 2))
        let a = world.engine(.a)
        let result = try await a.catchUp()
        #expect(result.partnerEvents.map(\.body.noteText) == ["old"])
        #expect(!result.isComplete)
        #expect(await a.missingEpoch == 2)
    }

    @Test func whileTheLoopIsRunning() async throws {
        let world = World()
        let a = world.engine(.a)
        var listener = await Listener(a)
        await a.start()
        try await listener.wait(for: .status(.online(.long)))
        _ = try await a.catchUp()
        try await world.send([.note("one")], from: .b)
        #expect(try await listener.partnerEvent().body.noteText == "one")
        _ = try await a.catchUp()
        try await world.send([.note("two")], from: .b)
        #expect(try await listener.partnerEvent().body.noteText == "two")
        await a.stop()
    }
}

// MARK: - Polling

@Suite(.timeLimit(.minutes(1))) struct PollingTests {
    private func engine(_ transport: ScriptedTransport, _ clock: TestClock) -> SyncEngine {
        SyncEngine(
            api: CoupleAPI(
                baseURL: URL(string: "https://example.invalid")!, transport: transport, token: Fixture.token(.a)),
            member: .a, keys: Fixture.keys(), store: MemorySyncStore(), clock: clock, random: FixedRandomSource())
    }

    private func page(latest: Int64 = 0) -> String {
        #"{"items":[],"latest":\#(latest),"stateRev":0,"now":1798214500000}"#
    }

    private func waits(_ transport: ScriptedTransport) async -> [String?] {
        await transport.requests.map { $0.query["wait"] }
    }

    @Test func changesToShortPollsWhereLongOnesAreCut() async throws {
        let clock = TestClock()
        // This network cuts every connection that is silent for 20 seconds.
        var answers: [ScriptedTransport.Answer] = []
        for _ in 0..<3 { answers += [.ok(page()), .noConnection(after: .seconds(20))] }
        answers += [.ok(page()), .ok(page(), after: .seconds(3)), .ok(page(), after: .seconds(3))]
        let transport = ScriptedTransport(answers, clock: clock)
        let engine = engine(transport, clock)
        var listener = await Listener(engine)
        await engine.start()
        try await listener.wait(for: .status(.online(.short)))
        while await transport.requests.count < 10 { await Task.yield() }
        #expect(await waits(transport) == ["0", "25", "0", "25", "0", "25", "0", "3", "3", "3"])
        await engine.stop()
    }

    @Test func aRequestThatWasReplacedDoesNotStartARace() async throws {
        let clock = TestClock()
        // The server ends the poll at once, because another request of this device took over.
        let transport = ScriptedTransport(
            [.ok(page()), .ok(page()), .ok(page()), .ok(page()), .ok(page(), after: .seconds(25)), .ok(page())],
            clock: clock)
        let engine = engine(transport, clock)
        await engine.start()
        while await transport.requests.count < 7 { await Task.yield() }
        // Growing pauses after each early answer, and none after a full wait.
        #expect(clock.sleeps == [.milliseconds(500), .seconds(1), .seconds(2), .milliseconds(500)])
        await engine.stop()
    }

    @Test func aClientWithoutACredentialNeedsPairing() async throws {
        let transport = ScriptedTransport()
        let engine = SyncEngine(
            api: CoupleAPI(baseURL: URL(string: "https://example.invalid")!, transport: transport), member: .a,
            keys: Fixture.keys(), store: MemorySyncStore(), clock: TestClock(), random: FixedRandomSource())
        var listener = await Listener(engine)
        await engine.start()
        try await listener.wait(for: .status(.needsPairing))
        #expect(await transport.requests.isEmpty)
    }
}
