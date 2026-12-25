import Foundation
import Testing

@testable import CoupleCore

/// Reads the updates of a channel one after the other.
private struct LiveListener {
    private var iterator: AsyncStream<LiveUpdate>.Iterator
    private(set) var messages: [ReceivedLiveMessage] = []
    private(set) var invitations: [InvitationState] = []
    private(set) var statuses: [ConnectionStatus] = []

    init(_ channel: LiveChannel) async {
        iterator = await channel.updates().makeAsyncIterator()
    }

    mutating func message() async throws -> ReceivedLiveMessage {
        let count = messages.count
        while messages.count == count { try await readOne() }
        return messages[count]
    }

    mutating func wait(for status: ConnectionStatus) async throws {
        while !statuses.contains(status) { try await readOne() }
    }

    /// Reads everything until the channel has stopped again.
    mutating func waitForStop() async throws {
        while statuses.count < 2 || statuses.last != .stopped { try await readOne() }
    }

    /// The next state of the invitation.
    mutating func invitation() async throws -> InvitationState {
        let count = invitations.count
        while invitations.count == count { try await readOne() }
        return invitations[count]
    }

    private mutating func readOne() async throws {
        switch await iterator.next() {
        case .message(let message): messages.append(message)
        case .invitation(let state): invitations.append(state)
        case .status(let status): statuses.append(status)
        case nil: throw Listener.Ended()
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct LiveChannelTests {
    private let session = WireID.session()

    private func channel(
        _ world: World, _ member: Member, _ kind: DeviceKind = .phone, isInviter: Bool = false, clock: TestClock? = nil
    ) -> LiveChannel {
        LiveChannel(
            session: session, api: world.api(member, kind), member: member, keys: Fixture.keys(), isInviter: isInviter,
            clock: clock ?? world.clock, random: FixedRandomSource())
    }

    /// An item as the partner's device would send it.
    private func item(
        _ bpm: Int, n: Int64, from sender: Member = .a, keys: CoupleKeys = Fixture.keys()
    ) throws -> SealedLiveItem {
        let box = try keys.seal(.heartRate(bpm: bpm, at: 0), session: session, n: n, from: sender)
        return SealedLiveItem(cursor: 0, sender: sender, n: n, epoch: keys.epoch, box: box, at: 1_798_214_500_000)
    }

    private func sentMessages(_ world: World) async throws -> [LiveMessage] {
        try await world.server.liveItems(session).map { try Fixture.keys().open($0, session: session) }
    }

    @Test func heartRatesArriveInOrder() async throws {
        let world = World()
        let a = channel(world, .a)
        let b = channel(world, .b)
        var atA = await LiveListener(a)
        var atB = await LiveListener(b)
        await a.start()
        await b.start()
        for bpm in [70, 72, 75] {
            await a.send(.heartRate(bpm: bpm, at: 5))
            #expect(try await atB.message().message == .heartRate(bpm: bpm, at: 5))
        }
        await b.send(.cheer(at: 6))
        #expect(try await atA.message().message == .cheer(at: 6))

        let numbers = await world.server.liveItems(session).filter { $0.sender == .a }.map(\.n)
        #expect(numbers.count == 3)
        #expect(zip(numbers, numbers.dropFirst()).allSatisfy { $0 < $1 })

        await a.stop()
        #expect(try await atB.message().message == .bye)
        #expect(await a.status == .stopped)
        await b.stop(sayingBye: false)
        #expect(try await sentMessages(world).filter { $0 == .bye }.count == 1)
    }

    @Test func pollsAsTheProtocolSuggests() async throws {
        let world = World()
        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await b.start()
        try await atB.wait(for: .online(.long))
        await world.server.waitUntil { $0.requests("GET /v1/live").count == 2 }
        #expect(await world.server.requests("GET /v1/live").map { $0.query["wait"] } == ["0", "20"])
        await b.stop()
        // Nothing was started, so there is nothing to say goodbye to.
        await channel(world, .a).stop()
        #expect(await world.server.liveItems(session).count == 1)
    }

    @Test func whoeverJoinsLateSeesHowOldTheValueIs() async throws {
        let world = World()
        let a = channel(world, .a)
        await a.start()
        await a.send(.heartRate(bpm: 64, at: 0))
        let session = session
        await world.server.waitUntil { $0.liveItems(session).count == 1 }
        world.server.clock.advance(by: .seconds(40))

        // The clock of this device is completely wrong, which must not matter.
        let clock = TestClock(now: 5_000_000)
        let b = channel(world, .b, clock: clock)
        var atB = await LiveListener(b)
        await b.start()
        let received = try await atB.message()
        #expect(received.serverTime == 1_798_214_500_000)
        #expect(received.deviceTime == 4_960_000)
        var feed = HeartFeed()
        feed.receive(bpm: 64, at: received.deviceTime)
        #expect(feed.state(at: clock.now()) == .reconnecting(lastBpm: 64, age: 40_000))
        #expect(await b.serverClock.serverTime(at: clock.now()) == world.server.clock.now())
        await a.stop()
        await b.stop()
    }

    @Test func repeatedAndOldItemsAreDropped() async throws {
        let world = World()
        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await b.start()
        let first = try item(70, n: 60_000)
        let second = try item(71, n: 65_000)
        let items = [
            first, first, second, first, try item(60, n: 1), try item(61, n: 60_000), try item(62, n: 59_999), second,
            try item(72, n: 70_000), second, first,
        ]
        for item in items { await world.server.insertLive(item, session: session) }
        while atB.messages.last?.n != 70_000 { _ = try await atB.message() }
        #expect(atB.messages.map(\.n) == [60_000, 65_000, 70_000])
        #expect(atB.messages.map(\.message) == [70, 71, 72].map { .heartRate(bpm: $0, at: 0) })
        await b.stop()
    }

    @Test func numbersOfACorrectedClock() {
        var numbers = ReceivedNumbers()
        // The clock was set back a little while the app started again, so the numbers overlap.
        for n: Int64 in [10_000, 12_000, 11_000, 12_001, 7_002] {
            #expect(numbers.isNew(n), "\(n)")
            numbers.insert(n)
        }
        for n: Int64 in [10_000, 11_000, 12_000, 7_002, 7_001, 0, -1, .min] { #expect(!numbers.isNew(n), "\(n)") }
        numbers.insert(.max)
        #expect(!numbers.isNew(.max) && !numbers.isNew(20_000))
    }

    /// The app starts again within the same session, and in between the clock was set back by two seconds.
    @Test func aClockThatWasSetBackBlocksNothing() async throws {
        let world = World()
        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await b.start()
        var clock = TestClock(now: world.clock.now() + 2_000)
        for round in 0..<2 {
            let a = channel(world, .a, clock: clock)
            await a.start()
            for bpm in [70 + round, 80 + round] {
                let measurement = LiveMessage.heartRate(bpm: bpm, at: 0)
                await a.send(measurement)
                #expect(try await atB.message().message == measurement)
            }
            await a.stop(sayingBye: false)
            clock = world.clock
        }
        #expect(atB.messages[2].n < atB.messages[1].n)
        await b.stop()
    }

    @Test func forgedItemsAreDroppedAndBlockNothing() async throws {
        let world = World()
        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await b.start()
        let otherKeys = try CoupleKeys(rawKey: CoupleKeys.newRawKey(), coupleId: Fixture.coupleId, epoch: 1)
        // Sealed by someone without the key, with a high number that would silence the partner.
        await world.server.insertLive(try item(200, n: 1_000_000, keys: otherKeys), session: session)
        // A genuine item to which the server gave a higher number.
        var renumbered = try item(66, n: 8)
        renumbered.n = 900_000
        await world.server.insertLive(renumbered, session: session)
        // From another key, and from another session.
        await world.server.insertLive(try item(67, n: 9, keys: Fixture.keys(epoch: 2)), session: session)
        var otherSession = try item(68, n: 10)
        otherSession.box = try Fixture.keys().seal(.heartRate(bpm: 68, at: 0), session: "other", n: 10, from: .a)
        await world.server.insertLive(otherSession, session: session)

        await world.server.insertLive(try item(69, n: 11), session: session)
        #expect(try await atB.message().n == 11)
        await b.stop()
    }

    @Test func aServerWithoutMemoryIsNoProblem() async throws {
        let world = World()
        let a = channel(world, .a)
        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await a.start()
        await b.start()
        await a.send(.heartRate(bpm: 70, at: 1))
        let first = try await atB.message()
        await a.send(.heartRate(bpm: 71, at: 2))
        _ = try await atB.message()

        let recorded = await world.server.liveItems(session)[0]
        await world.server.forgetLiveSessions()
        // The cursors start again, but what was heard before is still known.
        await world.server.insertLive(recorded, session: session)
        await a.send(.heartRate(bpm: 72, at: 3))
        #expect(try await atB.message().message == .heartRate(bpm: 72, at: 3))
        #expect(atB.messages.filter { $0.n == first.n }.count == 1)
        await a.stop()
        await b.stop()
    }

    @Test func onlyTheNewestMeasurementWaits() async throws {
        let world = World()
        let a = channel(world, .a)
        for message in [
            LiveMessage.heartRate(bpm: 70, at: 1), .hold(isDown: true, at: 2), .heartRate(bpm: 71, at: 3),
            .cheer(at: 4), .heartRate(bpm: 72, at: 5),
        ] {
            await a.send(message)
        }
        await a.start()
        let session = session
        await world.server.waitUntil { $0.liveItems(session).count == 3 }
        #expect(
            try await sentMessages(world) == [.hold(isDown: true, at: 2), .cheer(at: 4), .heartRate(bpm: 72, at: 5)])
        // Never more than five per second.
        #expect(world.clock.sleeps == [.milliseconds(200), .milliseconds(200)])
        await a.stop()
    }

    @Test func aRepetitionIsExactlyTheSame() async throws {
        let world = World()
        await world.server.fail("POST /v1/live", .lostAnswer, times: 2)
        let a = channel(world, .a)
        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await a.start()
        await b.start()
        await a.send(.hold(isDown: true, at: 1))
        await a.send(.hold(isDown: false, at: 2))
        #expect(try await atB.message().message == .hold(isDown: true, at: 1))
        #expect(try await atB.message().message == .hold(isDown: false, at: 2))
        let items = await world.server.liveItems(session)
        #expect(items.count == 4)
        #expect(Set(items.map(\.n)).count == 2 && Set(items.map(\.box)).count == 2)
        await a.stop()
        await b.stop()
    }

    @Test func whatIsTooLateIsNotSentAnyMore() async throws {
        let world = World()
        await world.server.fail("POST /v1/live", .lostRequest, times: 1_000)
        let a = channel(world, .a)
        await a.start()
        await a.send(.hold(isDown: true, at: 1))
        while world.clock.uptime() < .seconds(15) { await Task.yield() }
        await world.server.repair()
        await a.send(.cheer(at: 2))
        let session = session
        await world.server.waitUntil { !$0.liveItems(session).isEmpty }
        #expect(try await sentMessages(world) == [.cheer(at: 2)])
        await a.stop()
    }

    @Test func aMessageTheServerRefusesIsSkipped() async throws {
        let world = World()
        await world.server.fail("POST /v1/live", .status(400, code: "bad_request"))
        await world.server.fail("POST /v1/live", .status(429, headers: ["Retry-After": "3"]))
        let a = channel(world, .a)
        await a.start()
        await a.send(.hold(isDown: true, at: 1))
        await a.send(.cheer(at: 2))
        let session = session
        await world.server.waitUntil { !$0.liveItems(session).isEmpty }
        #expect(try await sentMessages(world) == [.cheer(at: 2)])
        #expect(world.clock.sleeps.contains(.seconds(3)))
        await a.stop()
    }

    @Test func numbersKeepRisingAfterARestart() async throws {
        let world = World()
        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await b.start()
        let before = channel(world, .a)
        await before.start()
        await before.send(.heartRate(bpm: 70, at: 1))
        let first = try await atB.message()
        await before.stop(sayingBye: false)

        // The app starts again within the same session.
        world.clock.advance(by: .seconds(4))
        let after = channel(world, .a)
        await after.start()
        await after.send(.heartRate(bpm: 71, at: 2))
        let second = try await atB.message()
        #expect(second.message == .heartRate(bpm: 71, at: 2))
        #expect(second.n > first.n)
        await after.stop()
        await b.stop()
    }

    @Test func receivingGoesOnAfterInterruptions() async throws {
        let world = World()
        await world.server.fail("GET /v1/live", .lostRequest, times: 3)
        let a = channel(world, .a)
        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await b.start()
        await a.start()
        await a.send(.cheer(at: 1))
        #expect(try await atB.message().message == .cheer(at: 1))
        await a.stop()
        await b.stop()
        #expect(try await sentMessages(world).last == .bye)
    }

    @Test func aRevokedDeviceStops() async throws {
        let world = World()
        await world.server.fail("GET /v1/live", .status(401, code: "unauthorized"))
        let a = channel(world, .a)
        var atA = await LiveListener(a)
        await a.start()
        try await atA.wait(for: .needsPairing)
        await a.send(.cheer(at: 1))
        // Not running any more, so there is no goodbye either.
        await a.stop()
        #expect(await world.server.requests("POST").isEmpty)
    }

    @Test func theEndOfThePair() async throws {
        let world = World()
        let a = channel(world, .a)
        var atA = await LiveListener(a)
        await a.start()
        try await atA.wait(for: .online(.long))
        await world.server.deleteCouple()
        while await a.status != .stopped { await Task.yield() }
    }

    @Test func breathingInStep() async throws {
        let world = World()
        // The device that invites is 90 seconds ahead of the server.
        let clock = TestClock(now: world.server.clock.now() + 90_000)
        let a = channel(world, .a, clock: clock)
        var atA = await LiveListener(a)
        await a.start()
        try await atA.wait(for: .online(.long))
        let start = await a.serverClock.serverTime(at: clock.now()) + 3_000
        #expect(start == world.server.clock.now() + 3_000)
        let plan = try #require(BreathPlan(start: start, pattern: [4_000, 2_000, 6_000]))
        await a.send(.breathe(plan))

        let b = channel(world, .b)
        var atB = await LiveListener(b)
        await b.start()
        #expect(try await atB.message().message == .breathe(plan))
        world.server.clock.advance(by: .seconds(5))
        #expect(plan.moment(at: world.server.clock.now()).phase == .inhale)
        await a.stop()
        await b.stop()
    }
}

// MARK: - Invitations

/// Person `a` invites, and person `b` answers.
@Suite(.timeLimit(.minutes(1))) struct InvitationTests {
    private let session = WireID.session()

    /// Pauses only end when the clock of the world is advanced, so the two minutes do not pass by themselves.
    private func inviter(_ world: World) -> LiveChannel {
        LiveChannel(
            session: session, api: world.api(.a), member: .a, keys: Fixture.keys(), isInviter: true, clock: world.clock,
            random: FixedRandomSource())
    }

    private func guest(_ world: World, keys: CoupleKeys = Fixture.keys()) -> LiveChannel {
        LiveChannel(
            session: session, api: world.api(.b), member: .b, keys: keys, clock: TestClock(), random: FixedRandomSource())
    }

    private var end: Timestamp { 1_798_214_500_000 + 120_000 }

    @Test func thePartnerJoinsAndLeaves() async throws {
        let world = World(holdsSleeps: true)
        let a = inviter(world)
        #expect(await a.invitation == .waiting(until: end))
        var atA = await LiveListener(a)
        await a.start()
        #expect(try await atA.invitation() == .waiting(until: end))

        let b = guest(world)
        var atB = await LiveListener(b)
        await b.start()
        await b.send(.join(at: 5))
        #expect(try await atA.invitation() == .joined)
        // The message itself is delivered as well.
        #expect(try await atA.message().message == .join(at: 5))
        await b.stop()
        #expect(try await atA.invitation() == .ended)
        await a.stop()
        // The person who was invited never sees anything about an invitation.
        try await atB.waitForStop()
        #expect(atB.invitations.isEmpty)
        #expect(await b.invitation == nil)
    }

    @Test func thePartnerAnswersLater() async throws {
        let world = World(holdsSleeps: true)
        let a = inviter(world)
        var atA = await LiveListener(a)
        await a.start()
        let b = guest(world)
        await b.start()
        await b.send(.later(at: 5))
        #expect(try await atA.invitation() == .waiting(until: end))
        #expect(try await atA.invitation() == .answeredLater)
        // Leaving the screen after that is no news, and neither is the end of the two minutes.
        await b.stop()
        #expect(try await atA.message().message == .later(at: 5))
        #expect(try await atA.message().message == .bye)
        world.clock.advance(by: .seconds(120))
        await a.stop()
        try await atA.waitForStop()
        #expect(atA.invitations == [.waiting(until: end), .answeredLater])
    }

    @Test func nobodyAnswersInTime() async throws {
        let world = World(holdsSleeps: true)
        let a = inviter(world)
        var atA = await LiveListener(a)
        await a.start()
        #expect(try await atA.invitation() == .waiting(until: end))
        while !world.clock.sleeps.contains(.seconds(120)) { await Task.yield() }
        world.clock.advance(by: .seconds(119))
        #expect(await a.invitation == .waiting(until: end))
        world.clock.advance(by: .seconds(1))
        #expect(try await atA.invitation() == .expired)
        // A new listener, for example another screen, sees it at once.
        var late = await LiveListener(a)
        #expect(try await late.invitation() == .expired)
        // The channel is still open. Whoever comes a little too late is welcome.
        let b = guest(world)
        await b.start()
        await b.send(.join(at: 5))
        #expect(try await atA.invitation() == .joined)
        await a.stop()
        await b.stop()
    }

    /// The app of the inviting person was in the background for a moment.
    @Test func anInterruptionDoesNotEndTheInvitation() async throws {
        let world = World(holdsSleeps: true)
        let a = inviter(world)
        var atA = await LiveListener(a)
        await a.start()
        while !world.clock.sleeps.contains(.seconds(120)) { await Task.yield() }
        world.clock.advance(by: .seconds(50))
        await a.stop(sayingBye: false)
        #expect(await a.invitation == .waiting(until: end))
        await a.start()
        // It is still the same two minutes.
        while !world.clock.sleeps.contains(.seconds(70)) { await Task.yield() }
        world.clock.advance(by: .seconds(70))
        #expect(try await atA.invitation() == .waiting(until: end))
        #expect(try await atA.invitation() == .expired)
        await a.stop()
    }

    @Test func givingUp() async throws {
        let world = World(holdsSleeps: true)
        let a = inviter(world)
        var atA = await LiveListener(a)
        let b = guest(world)
        var atB = await LiveListener(b)
        await a.start()
        await b.start()
        await a.stop()
        #expect(try await atA.invitation() == .waiting(until: end))
        #expect(try await atA.invitation() == .ended)
        #expect(try await atB.message().message == .bye)
        await b.stop()
    }

    /// Most messages lose their meaning after 15 seconds. An answer is worth waiting for the network.
    @Test func anAnswerIsWorthMorePatience() async throws {
        let world = World()
        // The pauses between these attempts add up to more than half a minute.
        await world.server.fail("POST /v1/live", .lostRequest, times: 12)
        let session = session
        let clock = TestClock()
        let b = LiveChannel(
            session: session, api: world.api(.b), member: .b, keys: Fixture.keys(), clock: clock, random: FixedRandomSource())
        await b.send(.hold(isDown: true, at: 1))
        await b.send(.join(at: 2))
        await b.start()
        await world.server.waitUntil { !$0.liveItems(session).isEmpty }
        #expect(clock.uptime() > .seconds(30))
        let messages = try await world.server.liveItems(session).map { try Fixture.keys().open($0, session: session) }
        #expect(messages == [.join(at: 2)])
        await b.stop()
    }

    @Test func anOldKeyEndsTheSession() async throws {
        let world = World()
        let session = session
        await world.server.beginEpoch(2)
        let b = guest(world)
        var atB = await LiveListener(b)
        await b.start()
        await b.send(.join(at: 1))
        try await atB.wait(for: .needsKey(epoch: 2))
        #expect(await world.server.liveItems(session).isEmpty)
        // With the new key a new channel takes part in the same session.
        let again = guest(world, keys: Fixture.keys(epoch: 2))
        await again.start()
        await again.send(.join(at: 1))
        await world.server.waitUntil { $0.liveItems(session).count == 1 }
        await again.stop()
    }

    @Test func everyStateAndMessage() {
        let waiting = InvitationState.waiting(until: 9)
        let states = [waiting, .joined, .answeredLater, .ended, .expired]
        func after(_ message: LiveMessage) -> [InvitationState] { states.map { $0.after(message) } }
        #expect(after(.join(at: 1)) == [.joined, .joined, .joined, .joined, .joined])
        #expect(after(.later(at: 1)) == [.answeredLater, .answeredLater, .answeredLater, .answeredLater, .answeredLater])
        #expect(after(.bye) == [.ended, .ended, .answeredLater, .ended, .expired])
        // Whoever sends a heart rate is there, even when the answer got lost.
        #expect(after(.heartRate(bpm: 70, at: 1)) == [.joined, .joined, .answeredLater, .ended, .joined])
        #expect(after(.unknown(kind: "wave")) == states)
    }
}
