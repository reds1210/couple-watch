import Foundation
import Testing

@testable import CoupleCore

/// Person `b` does not want to be disturbed at night. The device of person `a` has to take care of that, because the
/// server cannot read the profile.
@Suite(.timeLimit(.minutes(1))) struct QuietPartnerTests {
    /// In the world of these tests it is 00:01:40 in Taipei. The quiet hours end at 07:30.
    private let night: Timestamp = 1_798_214_500_000
    private let morning: Timestamp = 1_798_241_400_000

    private func profile(from start: String = "23:00", to end: String = "07:30", in zone: String = "Asia/Taipei") throws -> StateBody {
        let hours = QuietHours(from: try #require(TimeOfDay(start)), to: try #require(TimeOfDay(end)))
        return .profile(Profile(name: "Kiwi", quietHours: hours, timeZoneName: zone))
    }

    private let touch = EventBody.touch(TouchBody(pattern: .single))
    private let invitation = EventBody.live(LiveInvitation(kind: .heart))

    /// A device of `a` that knows the profile of `b`, and nothing else.
    private func informedStore(_ world: World) async throws -> MemorySyncStore {
        let store = MemorySyncStore()
        _ = try await world.engine(.a, store: store).catchUp()
        return store
    }

    // MARK: Events

    @Test func theNotificationComesInTheMorning() async throws {
        let world = World()
        try await world.share([profile()], from: .b)
        let a = world.engine(.a)
        var atA = await Listener(a)
        await a.start()
        _ = try await atA.partnerState()
        let event = try await a.send(touch)
        #expect(event.quietUntil == morning)
        #expect(try await atA.sent() == event)
        #expect(await world.server.delays[event.id] == morning)
        #expect(await world.server.events.map(\.notify) == [.touch])
        // Whoever opens the app gets it at once.
        #expect(try await world.engine(.b).catchUp().partnerEvents.map(\.id) == [event.id])
        await a.stop()
    }

    /// A widget, an intent or the button of a notification: another process that has only the store.
    @Test func theStoredProfileIsEnough() async throws {
        let world = World()
        try await world.share([profile()], from: .b)
        let store = try await informedStore(world)
        let count = await world.server.requests.count
        let widget = world.engine(.a, store: store)
        let event = try await widget.send(touch)
        // The answer for the screen needs no network.
        #expect(event.quietUntil == morning)
        #expect(await world.server.requests.count == count)
        #expect(await widget.flush() == 0)
        #expect(await world.server.delays[event.id] == morning)
        // The clock of the server is confirmed first, but nothing else is asked for.
        #expect(await world.server.requests.dropFirst(count).map(\.line) == ["GET /v1/couple", "POST /v1/events"])
    }

    @Test func otherKindsDoNotWait() async throws {
        let world = World()
        try await world.share([profile()], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        for kind in [NotifyKind.urgent, .silent] {
            let event = try await a.send(.note("x"), notify: kind)
            #expect(event.quietUntil == nil)
        }
        #expect(await a.flush() == 0)
        #expect(await world.server.events.map(\.notify) == [.urgent, .silent])
        #expect(await world.server.delays.isEmpty)
    }

    @Test func duringTheDay() async throws {
        let world = World()
        // For this person it is early in the evening.
        try await world.share([profile(in: "Europe/Berlin")], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        for body in [touch, invitation, .note("x")] {
            let event = try await a.send(body)
            #expect(event.quietUntil == nil)
        }
        #expect(await a.flush() == 0)
        #expect(await world.server.events.map(\.notify) == [.touch, .touch, .message])
        #expect(await world.server.delays.isEmpty)
    }

    /// An event may wait for the network for hours. What counts is the moment when it is sent.
    @Test func itIsDecidedWhenTheEventLeaves() async throws {
        let world = World()
        try await world.share([profile()], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        var atA = await Listener(a)
        let first = try await a.send(touch)
        #expect(first.quietUntil == morning)
        world.advance(by: .seconds(8 * 3_600))
        #expect(await a.flush() == 0)
        #expect(try await atA.sent() == OutgoingEvent(id: first.id, quietUntil: nil))

        // The other way round: written in the evening, and sent in the next night.
        let second = try await a.send(touch)
        #expect(second.quietUntil == nil)
        world.advance(by: .seconds(16 * 3_600))
        #expect(await a.flush() == 0)
        let end = morning + 24 * 3_600_000
        #expect(try await atA.sent() == OutgoingEvent(id: second.id, quietUntil: end))
        #expect(await world.server.delays == [second.id: end])
    }

    /// The night when the clocks go back has 25 hours, but the server takes at most 24.
    @Test func neverLaterThanTheServerAllows() async throws {
        // 2026-10-25, 00:00:30 in Berlin.
        let world = World(now: 1_792_879_230_000)
        try await world.share([profile(from: "00:00", to: "23:59", in: "Europe/Berlin")], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        let event = try await a.send(touch)
        #expect(await a.flush() == 0)
        let latest: Timestamp = world.clock.now() + (24 * 3_600_000 - 60_000)
        #expect(event.quietUntil == latest)
        #expect(await world.server.delays[event.id] == event.quietUntil)
    }

    /// This device believes that it is night, but its clock is wrong. Nothing must be held back because of that.
    @Test func aWrongClockIsCorrectedFirst() async throws {
        // In Taipei it is 12:01:40.
        let world = World(now: night + 12 * 3_600_000)
        try await world.share([profile()], from: .b)
        let wrong = TestClock(now: night)
        let a = world.engine(.a, store: try await informedStore(world), clock: wrong)
        let event = try await a.send(touch)
        #expect(event.quietUntil == morning)
        #expect(await a.flush() == 0)
        #expect(await world.server.events.count == 1)
        #expect(await world.server.delays.isEmpty)
        // Now it is known.
        #expect(try await a.send(touch).quietUntil == nil)
    }

    // MARK: Invitations

    @Test func anInvitationWakesNobody() async throws {
        let world = World()
        try await world.share([profile()], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        await #expect(throws: SendError.quietHours(until: morning)) { try await a.send(invitation) }
        #expect(await a.unsentCount == 0)

        // Without a network nobody knows whether the app is open.
        await world.server.fail("GET /v1/couple", .lostRequest)
        await #expect(throws: SendError.quietHours(until: morning)) { try await a.send(invitation) }
        #expect(await world.server.requests("POST").isEmpty)
        // Other things are still possible.
        try await a.send(touch)
        #expect(await a.flush() == 0)
    }

    @Test func anInvitationReachesAnOpenAppWithoutANotification() async throws {
        let world = World()
        try await world.share([profile()], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        let b = world.engine(.b, .watch)
        var atB = await Listener(b)
        await b.start()
        try await atB.wait(for: .status(.online(.long)))
        let event = try await a.send(invitation)
        #expect(event.quietUntil == nil)
        #expect(await a.flush() == 0)
        let received = try await atB.partnerEvent()
        #expect(received.id == event.id && received.notify == .silent)
        #expect(await world.server.delays.isEmpty)
        // The last request of this app has arrived, and is waiting for news.
        await world.server.waitUntil { !$0.requests("GET /v1/events?after=2").isEmpty }
        await b.stop()

        // Half a minute later the app may be closed.
        world.advance(by: .seconds(31))
        await #expect(throws: SendError.quietHours(until: morning)) { try await a.send(invitation) }
    }

    /// Whatever a sleeping person's devices do in the background is no sign that someone is awake.
    @Test func workInTheBackgroundIsNoOpenApp() async throws {
        let world = World()
        try await world.share([profile()], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        let b = world.engine(.b)
        _ = try await b.catchUp(.peek)
        try await b.share(.mood(CurrentMood(mood: .tired, at: 1)))
        #expect(await b.flush() == 0)
        await #expect(throws: SendError.quietHours(until: morning)) { try await a.send(invitation) }
        // This is what an app on the screen does.
        _ = try await b.catchUp()
        try await a.send(invitation)
        #expect(await a.unsentCount == 1)
    }

    /// The invitation was made just before the quiet hours, and leaves the device just after they have begun.
    @Test func theQuietHoursBeginWhileAnInvitationIsWaiting() async throws {
        // In Taipei it is 22:59:30.
        let world = World(now: night - 3_730_000)
        try await world.share([profile()], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        let id = try await a.send(invitation).id
        world.advance(by: .seconds(60))
        #expect(await a.flush() == 0)
        #expect(await world.server.events.map(\.id) == [id])
        #expect(await world.server.events.map(\.notify) == [.silent])
        #expect(await world.server.delays.isEmpty)
    }

    /// The pair was deleted. The question whether the app is open is the first to find out.
    @Test func theEndOfThePairIsNoticed() async throws {
        let world = World()
        try await world.share([profile()], from: .b)
        let a = world.engine(.a, store: try await informedStore(world))
        var atA = await Listener(a)
        await world.server.deleteCouple()
        try await a.send(invitation)
        try await atA.wait(for: .unpaired)
        #expect(await a.unsentCount == 0)
    }
}
