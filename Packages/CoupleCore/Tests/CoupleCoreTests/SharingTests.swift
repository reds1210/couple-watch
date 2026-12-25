import Foundation
import Testing

@testable import CoupleCore

/// What a person has switched off must not reach the partner, whatever the two own devices know at that moment.
@Suite(.timeLimit(.minutes(1))) struct SharingTests {
    private func health(heartRate: Double? = 72, steps: Double? = 4_000) -> StateBody {
        var health = HealthSnapshot()
        health.heartRate = heartRate.map { HealthValue($0, at: 10) }
        health.steps = steps.map { HealthValue($0, at: 10) }
        return .health(health)
    }

    private func trend(heartRate: Double? = 74) throws -> StateBody {
        var day = HealthTrend.Day(day: try #require(CalendarDay("2026-12-26")))
        day.heartRate = heartRate
        day.steps = 9_000
        return .trend(HealthTrend(days: [day]))
    }

    private let location = StateBody.location(SharedLocation(latitude: 1, longitude: 2, accuracy: 3, at: 4))
    private let cycle = StateBody.cycle(CycleInfo(periods: []))

    /// Reads everything that person `a` ever stored, like a very curious partner. No value may contain more than the
    /// settings that were on the server at that moment, and in the end nothing may be left over from before.
    private func expectNoLeak(in world: World) async throws {
        var settings = SharingSettings()
        for state in await world.server.history where state.sender == .a {
            let body = try Fixture.keys().open(state)
            if case .settings(let new)? = body {
                settings = new
            } else {
                #expect(body?.limited(to: settings) == body, "revision \(state.rev)")
            }
        }
        for state in await world.server.states.values where state.sender == .a {
            let body = try Fixture.keys().open(state)
            #expect(body?.limited(to: settings) == body, "\(state.slot) at the end")
        }
    }

    // MARK: Two own devices

    /// The phone turns the heart rate off. The watch does not know that yet and goes on uploading.
    @Test func aWatchWithOldSettingsCannotBringTheHeartRateBack() async throws {
        let world = World()
        let phone = world.engine(.a)
        let watch = world.engine(.a, .watch)
        try await phone.setSharing(true, of: [.heartRate, .steps])
        #expect(await phone.flush() == 0)
        try await watch.share(health())
        #expect(await watch.flush() == 0)
        #expect(try await world.state(.health, of: .a) == health())

        world.advance(by: .seconds(5))
        try await phone.setSharing(false, of: [.heartRate])
        #expect(await phone.flush() == 0)
        #expect(try await world.state(.health, of: .a) == health(heartRate: nil))

        world.advance(by: .seconds(5))
        #expect(await watch.sharing.items == [.heartRate, .steps])
        try await watch.share(health(heartRate: 75, steps: 4_100))
        #expect(await watch.flush() == 0)
        // The server has refused the first attempt. The second one was made with the new settings.
        #expect(await watch.sharing.items == [.steps])
        #expect(try await world.state(.health, of: .a) == health(heartRate: nil, steps: 4_100))
        let settings = await world.server.requests("PUT /v1/state/health").compactMap { request in
            try? WireJSON.decode(PutStateRequest.self, from: request.body ?? Data()).settings
        }
        let start: Timestamp = world.clock.now() - 10_000
        #expect(settings == [start, start + 5_000, start, start + 5_000])
        try await expectNoLeak(in: world)
    }

    /// The same while both are running and nobody waits for anybody.
    @Test func switchesAndUploadsAtTheSameTime() async throws {
        let world = World()
        let phone = world.engine(.a)
        let watch = world.engine(.a, .watch)
        try await phone.setSharing(true, of: [.heartRate, .steps, .location])
        #expect(await phone.flush() == 0)
        await phone.start()
        await watch.start()
        await world.server.fail("PUT /v1/state/settings", .lostAnswer, times: 2)
        await world.server.fail("PUT /v1/state/health", .lostRequest, times: 2)
        let trend = try trend()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<15 {
                group.addTask { try await watch.share(health(heartRate: 60 + Double(index))) }
                group.addTask { try await watch.share(location) }
                group.addTask { try await phone.share(trend) }
                group.addTask { try await phone.setSharing(index % 2 == 0, of: [.heartRate, .location]) }
                group.addTask { try await phone.setSharing(index % 3 == 0, of: [.steps]) }
            }
            try await group.waitForAll()
        }
        world.advance(by: .seconds(1))
        try await phone.setSharing(false, of: [.heartRate, .location])
        try await phone.setSharing(true, of: [.steps])
        await phone.stop()
        while await phone.flush() > 0 {}
        #expect(await phone.sharing.items == [.steps])
        // The watch may still have a location and older health values in its hands.
        try await watch.share(health(heartRate: 99))
        await watch.stop()
        while await watch.flush() > 0 {}
        #expect(try await world.state(.health, of: .a) == health(heartRate: nil))
        #expect(try await world.state(.location, of: .a) == nil)
        try await expectNoLeak(in: world)
    }

    /// The clock of the watch is half a minute ahead. With its own time the phone could not replace such a value.
    @Test func aValueFromTheFutureDisappearsAsWell() async throws {
        let world = World()
        try await world.setSharing(true, of: [.heartRate, .steps, .location], for: .a)
        let clock = TestClock()
        let watch = world.engine(.a, .watch, clock: clock)
        _ = try await watch.catchUp()
        clock.advance(by: .seconds(30))
        try await watch.share(health())
        try await watch.share(location)
        #expect(await watch.flush() == 0)
        let time = try #require(await world.server.states["a-health"]).at
        #expect(time == world.clock.now() + 30_000)

        world.advance(by: .seconds(1))
        try await world.setSharing(false, of: [.heartRate, .location], for: .a)
        #expect(try await world.state(.health, of: .a) == health(heartRate: nil))
        #expect(await world.server.states["a-health"]?.at == time + 1)
        #expect(await world.server.states["a-location"]?.isDeleted == true)
    }

    /// The phone dies between the two steps. The settings are on the server, but the old value is still there.
    @Test func theOtherDeviceCleansUp() async throws {
        let world = World()
        let phone = world.engine(.a)
        try await phone.setSharing(true, of: [.heartRate, .steps, .cycle])
        try await phone.share(health())
        try await phone.share(cycle)
        #expect(await phone.flush() == 0)
        world.advance(by: .seconds(5))
        await world.server.fail("PUT /v1/state/health", .lostRequest)
        try await phone.setSharing(false, of: [.heartRate, .cycle])
        #expect(await phone.flush() == 1)
        #expect(try await world.state(.settings, of: .a) == .settings(SharingSettings([.steps])))
        #expect(try await world.state(.health, of: .a) == health())

        _ = try await world.engine(.a, .watch).catchUp()
        #expect(try await world.state(.health, of: .a) == health(heartRate: nil))
        #expect(try await world.state(.cycle, of: .a) == nil)
        try await expectNoLeak(in: world)
    }

    /// Two switches on two devices. The second device has not heard of the first change.
    @Test func eachDeviceOnlyMovesItsOwnSwitch() async throws {
        let world = World()
        let phone = world.engine(.a)
        let watch = world.engine(.a, .watch)
        try await phone.setSharing(true, of: [.heartRate, .steps])
        #expect(await phone.flush() == 0)
        _ = try await watch.catchUp()
        world.advance(by: .seconds(1))
        try await phone.setSharing(false, of: [.heartRate])
        #expect(await phone.flush() == 0)
        world.advance(by: .seconds(1))
        try await watch.setSharing(true, of: [.sleep])
        #expect(await watch.sharing.items == [.heartRate, .steps, .sleep])
        #expect(await watch.flush() == 0)
        // The heart rate stays off.
        #expect(await watch.sharing.items == [.steps, .sleep])
        #expect(try await world.state(.settings, of: .a) == .settings(SharingSettings([.steps, .sleep])))
    }

    @Test func aChangeThatArrivesTooLateCanOnlySwitchOff() async throws {
        let world = World()
        let phone = world.engine(.a)
        let watch = world.engine(.a, .watch)
        try await watch.setSharing(true, of: [.steps, .sleep])
        #expect(await watch.flush() == 0)
        world.advance(by: .seconds(1))
        // The phone has no network. Nobody knows whether these are still the latest decisions of this person.
        try await phone.setSharing(true, of: [.location])
        try await phone.setSharing(false, of: [.steps])
        world.advance(by: .seconds(60))
        try await watch.setSharing(true, of: [.noise])
        #expect(await watch.flush() == 0)
        #expect(await phone.flush() == 0)
        #expect(try await world.state(.settings, of: .a) == .settings(SharingSettings([.sleep, .noise])))
        #expect(await phone.sharing.items == [.sleep, .noise])
    }

    // MARK: One call for everything

    @Test func switchingOffHappensInTheRightOrder() async throws {
        let world = World()
        let a = world.engine(.a)
        try await a.setSharing(true, of: Set(SharingItem.all))
        for state in [health(), try trend(), location, cycle] { try await a.share(state) }
        #expect(await a.flush() == 0)
        let before = await world.server.states
        let count = await world.server.requests.count
        world.advance(by: .seconds(5))
        try await a.setSharing(false, of: [.heartRate, .location, .cycle])
        // A new value is waiting as well. It must not overtake the settings.
        try await a.share(health(heartRate: 99, steps: 1))
        #expect(await a.unsentCount == 2)
        #expect(await a.flush() == 0)
        let changes = await world.server.requests.dropFirst(count).filter { $0.method != .get }
        #expect(
            changes.map { "\($0.method.rawValue) \($0.url.lastPathComponent)" } == [
                "PUT settings", "PUT health", "PUT trend", "DELETE location", "DELETE cycle", "PUT health",
            ])
        // Exactly one millisecond later than what was there, so nothing newer can get lost.
        let after = await world.server.states
        for key in ["a-trend", "a-location", "a-cycle"] {
            let time = try #require(before[key]).at
            #expect(after[key]?.at == time + 1, "\(key)")
        }
        let onlySteps = try trend(heartRate: nil)
        #expect(try await world.state(.health, of: .a) == health(heartRate: nil, steps: 1))
        #expect(try await world.state(.trend, of: .a) == onlySteps)
        #expect(after["a-location"]?.isDeleted == true && after["a-cycle"]?.isDeleted == true)
        try await expectNoLeak(in: world)
    }

    /// The app is terminated at every possible point of the way.
    @Test(arguments: [
        "GET /v1/couple", "GET /v1/state", "PUT /v1/state/settings", "PUT /v1/state/health", "PUT /v1/state/trend",
        "DELETE /v1/state/location",
    ])
    func anInterruptedChangeIsFinishedLater(_ line: String) async throws {
        let onlySteps = try trend(heartRate: nil)
        for fault in [FakeServer.Fault.lostRequest, .lostAnswer] {
            let world = World()
            try await world.setSharing(true, of: [.heartRate, .steps, .location], for: .a)
            try await world.share([health(), trend(), location], from: .a)
            world.advance(by: .seconds(5))

            let store = MemorySyncStore()
            await world.server.fail(line, fault)
            let before = world.engine(.a, store: store)
            try await before.setSharing(false, of: [.heartRate, .location])
            #expect(await before.flush() == 1)
            let after = world.engine(.a, store: store)
            #expect(await after.unsentCount == 1)
            #expect(await after.sharing.items.isDisjoint(with: [.heartRate, .location]))
            #expect(await after.flush() == 0)
            #expect(try await world.state(.settings, of: .a) == .settings(SharingSettings([.steps])))
            #expect(try await world.state(.health, of: .a) == health(heartRate: nil))
            #expect(try await world.state(.trend, of: .a) == onlySteps)
            #expect(try await world.state(.location, of: .a) == nil)
            try await expectNoLeak(in: world)
        }
    }

    @Test func nothingLeftToShareIsDeleted() async throws {
        let world = World()
        let a = world.engine(.a)
        try await a.setSharing(true, of: [.heartRate, .steps, .sleep])
        try await a.share(health())
        try await a.share(try trend())
        #expect(await a.flush() == 0)
        world.advance(by: .seconds(5))
        // Sleep stays on, but there is no value for it.
        try await a.setSharing(false, of: [.heartRate, .steps])
        #expect(await a.flush() == 0)
        #expect(await world.server.states["a-health"]?.isDeleted == true)
        #expect(await world.server.states["a-trend"]?.isDeleted == true)
        let count = await world.server.requests("PUT").count
        try await a.share(health())
        #expect(await a.flush() == 0)
        #expect(await world.server.requests("PUT").count == count)
    }

    @Test func theCompleteSettingsAtOnce() async throws {
        let world = World()
        let a = world.engine(.a)
        #expect(await a.sharing == SharingSettings())
        try await a.share(.settings(SharingSettings([.heartRate, .location])))
        // Visible at once, long before the server knows it, and after a restart.
        #expect(await a.sharing.items == [.heartRate, .location])
        #expect(await a.flush() == 0)
        try await a.share(location)
        #expect(await a.flush() == 0)
        world.advance(by: .seconds(1))
        try await a.share(.settings(SharingSettings([.heartRate, .cycle])))
        #expect(await a.flush() == 0)
        #expect(try await world.state(.settings, of: .a) == .settings(SharingSettings([.heartRate, .cycle])))
        #expect(try await world.state(.location, of: .a) == nil)
        // Removing the settings is the same as switching everything off.
        world.advance(by: .seconds(1))
        await a.removeState(.settings)
        #expect(await a.flush() == 0)
        #expect(try await world.state(.settings, of: .a) == .settings(SharingSettings()))
    }

    @Test func switchesOfANewerVersionAreLeftAlone() async throws {
        let world = World()
        let new = SharingItem(rawValue: "mindful")
        try await world.setSharing(true, of: [new, .steps], for: .a)
        world.advance(by: .seconds(1))
        try await world.setSharing(false, of: [.steps], for: .a)
        world.advance(by: .seconds(1))
        try await world.setSharing(true, of: [.sleep], for: .a)
        #expect(try await world.state(.settings, of: .a) == .settings(SharingSettings([new, .sleep])))
    }

    // MARK: Uploading

    @Test func atFirstNothingIsShared() async throws {
        let world = World()
        let a = world.engine(.a)
        for state in [health(), try trend(), location, cycle] { try await a.share(state) }
        #expect(await a.flush() == 0)
        #expect(await world.server.requests("PUT").isEmpty)
        #expect(await world.server.states.isEmpty)
    }

    @Test func whatWasSwitchedOnElsewhereIsShared() async throws {
        let world = World()
        let watch = world.engine(.a, .watch)
        try await watch.share(location)
        #expect(await watch.flush() == 0)
        try await world.setSharing(true, of: [.location], for: .a)
        // This device has not heard of it, and asks before it gives up the value.
        try await watch.share(location)
        #expect(await watch.flush() == 0)
        #expect(try await world.state(.location, of: .a) == location)
    }

    /// The server insists on newer settings, but does not show any. The value waits.
    @Test func aRefusalThatNobodyCanExplain() async throws {
        let world = World()
        try await world.setSharing(true, of: [.steps, .heartRate], for: .a)
        await world.server.fail("PUT /v1/state/health", .status(409, code: "stale_settings"), times: 2)
        let a = world.engine(.a)
        try await a.share(health())
        #expect(await a.flush() == 1)
        await a.start()
        await world.server.waitUntil { $0.states["a-health"] != nil }
        #expect(await world.server.requests("PUT /v1/state/health").count == 3)
        #expect(world.clock.sleeps.contains(.milliseconds(500)))
        await a.stop()
    }

    /// The clock of the device jumped five minutes ahead, and the server has moved the time of the settings back.
    @Test func whatCountsIsTheTimeOnTheServer() async throws {
        let world = World()
        let phone = world.engine(.a)
        try await phone.share(.profile(Profile(name: "Kiwi")))
        #expect(await phone.flush() == 0)
        world.clock.advance(by: .seconds(300))
        try await phone.setSharing(true, of: [.heartRate, .steps])
        try await phone.share(health())
        #expect(await phone.flush() == 0)
        let time = try #require(await world.server.states["a-settings"]).at
        #expect(time == world.server.clock.now() + 60_000)
        let request = try #require(await world.server.requests("PUT /v1/state/health").first?.body)
        // A higher number would claim to know settings that do not exist yet.
        #expect(try WireJSON.decode(PutStateRequest.self, from: request).settings == time)
        #expect(try await world.state(.health, of: .a) == health())
    }

    // MARK: Events

    @Test func alertsAndArrivalsHaveTheirOwnSwitch() async throws {
        let world = World()
        let watch = world.engine(.a, .watch)
        var updates = await Listener(watch)
        let alert = EventBody.alert(AlertBody(kind: .fall, measuredAt: 0))
        let arrival = EventBody.arrive(ArrivalBody(place: "home"))
        for body in [alert, arrival] {
            let id = try await watch.send(body).id
            #expect(await watch.flush() == 0)
            try await updates.wait(for: .notSent(id: id, reason: .notShared))
        }
        #expect(await world.server.events.isEmpty)

        try await world.setSharing(true, of: [.alert, .location], for: .a)
        var ids: [String] = []
        for body in [alert, arrival] { ids.append(try await watch.send(body).id) }
        #expect(await watch.flush() == 0)
        #expect(await world.server.events.map(\.id) == ids)
        #expect(await world.server.events.map(\.notify) == [.urgent, .message])

        // Switched off on the phone, and the watch has not heard of it.
        world.advance(by: .seconds(1))
        try await world.setSharing(false, of: [.alert], for: .a)
        #expect(await watch.sharing.items.contains(.alert))
        _ = try await watch.send(alert)
        #expect(await watch.flush() == 0)
        #expect(await world.server.events.count == 2)
        // Without an answer nobody knows, so it waits.
        await world.server.fail("GET /v1/state", .lostRequest)
        _ = try await watch.send(arrival)
        #expect(await watch.flush() == 1)
        #expect(await watch.flush() == 0)
        #expect(await world.server.events.count == 3)
    }

    // MARK: New keys

    /// Everything is sealed again with the key of the new pairing, and keeps its time. The time of the settings as well,
    /// otherwise the other own device would have to start all over.
    @Test func aNewPairingOfThePartner() async throws {
        let world = World()
        let newKeys = Fixture.keys(epoch: 2)
        let a = world.engine(.a)
        try await a.setSharing(true, of: [.heartRate, .steps, .location])
        try await a.share(health())
        try await a.share(location)
        #expect(await a.flush() == 0)
        let before = await world.server.states
        world.advance(by: .seconds(60))
        await world.server.beginEpoch(2)
        await a.update(keys: newKeys)
        #expect(await a.flush() == 0)
        let after = await world.server.states
        #expect(Set(after.keys) == ["a-settings", "a-health", "a-location"])
        for (key, state) in after {
            #expect(state.epoch == 2 && state.at == before[key]?.at, "\(key)")
        }
        #expect(try await world.state(.health, of: .a, keys: newKeys) == health())
        let result = try await world.engine(.b, keys: newKeys).catchUp(.peek)
        #expect(result.updates.count == 2)
    }

    /// The new phone of this person does not know the old key, so it cannot read what was shared before.
    @Test func aNewPhoneStartsWithEverythingSwitchedOff() async throws {
        let world = World()
        let newKeys = Fixture.keys(epoch: 2)
        try await world.setSharing(true, of: [.heartRate, .steps, .location], for: .a)
        try await world.share([health(), location], from: .a)
        world.advance(by: .seconds(60))
        await world.server.beginEpoch(2)

        let phone = world.engine(.a, keys: newKeys)
        _ = try await phone.catchUp()
        #expect(await phone.sharing.items.isEmpty)
        try await phone.setSharing(true, of: [.steps])
        #expect(await phone.flush() == 0)
        #expect(try await world.state(.settings, of: .a, keys: newKeys) == .settings(SharingSettings([.steps])))
        // Nobody can tell any more whether these contain something that is off now.
        #expect(await world.server.states["a-health"]?.isDeleted == true)
        #expect(await world.server.states["a-location"]?.isDeleted == true)
    }
}
