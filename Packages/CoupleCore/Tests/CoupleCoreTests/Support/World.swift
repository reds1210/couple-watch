import Foundation
import Testing

@testable import CoupleCore

/// One server and the devices of two people.
struct World {
    let clock: TestClock
    let server: FakeServer

    /// All clocks agree and pauses end at once. With `holdsSleeps`, pauses never end by themselves.
    init(holdsSleeps: Bool = false) {
        clock = TestClock(holdsSleeps: holdsSleeps)
        server = FakeServer(clock: TestClock())
    }

    func api(_ member: Member, _ kind: DeviceKind = .phone) -> CoupleAPI {
        CoupleAPI(baseURL: URL(string: "https://example.invalid")!, transport: server, token: Fixture.token(member, kind))
    }

    func engine(
        _ member: Member, _ kind: DeviceKind = .phone, keys: CoupleKeys = Fixture.keys(), olderKeys: [CoupleKeys] = [],
        store: any SyncStore = MemorySyncStore(), resumingAfter seq: Int64? = nil, clock: TestClock? = nil,
        settings: SyncEngine.Settings = .init()
    ) -> SyncEngine {
        SyncEngine(
            api: api(member, kind), member: member, keys: keys, olderKeys: olderKeys, store: store,
            resumingAfter: seq, clock: clock ?? self.clock, random: FixedRandomSource(), settings: settings)
    }

    /// Lets a person send events from a device that is used only for this.
    func send(_ bodies: [EventBody], from member: Member, keys: CoupleKeys = Fixture.keys()) async throws {
        let engine = engine(member, keys: keys)
        for body in bodies { try await engine.send(body) }
        #expect(await engine.flush() == 0)
    }

    func share(_ states: [StateBody], from member: Member, keys: CoupleKeys = Fixture.keys()) async throws {
        let engine = engine(member, keys: keys)
        for state in states { try await engine.share(state) }
        #expect(await engine.flush() == 0)
    }
}

/// Reads the updates of an engine one after the other.
struct Listener {
    struct Ended: Error {}

    private var iterator: AsyncStream<SyncUpdate>.Iterator
    /// Everything that was read so far.
    private(set) var seen: [SyncUpdate] = []

    init(_ engine: SyncEngine) async {
        iterator = await engine.updates().makeAsyncIterator()
    }

    /// Reads until an update fits, and returns what `select` makes of it.
    @discardableResult
    mutating func next<Result>(_ select: (SyncUpdate) -> Result?) async throws -> Result {
        while let update = await iterator.next() {
            seen.append(update)
            if let result = select(update) { return result }
        }
        throw Ended()
    }

    mutating func wait(for expected: SyncUpdate) async throws {
        try await next { $0 == expected ? true : nil }
    }

    mutating func partnerEvent() async throws -> ReceivedEvent {
        try await next { if case .partnerEvent(let event) = $0 { event } else { nil } }
    }

    mutating func ownEvent() async throws -> ReceivedEvent {
        try await next { if case .ownEvent(let event) = $0 { event } else { nil } }
    }

    mutating func partnerState() async throws -> ReceivedState {
        try await next { if case .partnerState(let state) = $0 { state } else { nil } }
    }

    mutating func ownState() async throws -> ReceivedState {
        try await next { if case .ownState(let state) = $0 { state } else { nil } }
    }

    mutating func receipt() async throws -> Receipt {
        try await next { if case .receipt(let receipt) = $0 { receipt } else { nil } }
    }

    /// The id of the next event that has reached the server.
    mutating func sentId() async throws -> String {
        try await next { if case .sent(let id, _) = $0 { id } else { nil } }
    }

    /// Reads until a request has failed.
    mutating func offline() async throws {
        try await next { if case .status(.offline(let time)) = $0 { time } else { nil } }
    }

    /// The events and states among everything that was read, without the changes of the connection.
    var content: [SyncUpdate] {
        seen.filter { if case .status = $0 { false } else { true } }
    }
}

extension EventBody {
    /// A mood with a text that tells it apart from others.
    static func note(_ text: String) -> EventBody {
        .mood(MoodBody(mood: .calm, text: text))
    }

    var noteText: String? {
        if case .mood(let mood) = self { return mood.text }
        return nil
    }
}
