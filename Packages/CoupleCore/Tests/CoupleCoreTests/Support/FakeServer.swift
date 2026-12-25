import Foundation

@testable import CoupleCore

/// The server of section 5 in memory, as far as `SyncEngine` and `LiveChannel` need it.
///
/// It really waits during a long poll, creates receipts, checks epochs and sharing settings, and never looks into a box.
actor FakeServer: HTTPTransport {
    enum Fault: Sendable {
        /// The request is on its way until `release()`.
        case delayed
        /// The request never arrives.
        case lostRequest
        /// The server does its work, but the answer gets lost on the way back.
        case lostAnswer
        case status(Int, code: String = "", headers: [String: String] = [:])
    }

    private struct Device: Hashable {
        let member: Member
        let kind: DeviceKind
    }

    private struct PlannedFault {
        let line: String
        let fault: Fault
        var count: Int
    }

    let clock: TestClock
    private(set) var requests: [HTTPRequest] = []
    private(set) var log: [LogItem] = []
    private(set) var states: [String: SealedState] = [:]
    /// Every version that was ever stored, and therefore everything that the partner could have seen.
    private(set) var history: [SealedState] = []
    /// The `later` of each event.
    private(set) var delays: [String: Timestamp] = [:]
    private(set) var epoch = 1
    /// When each device last had the app open.
    private var lastOpened: [Device: Timestamp] = [:]
    private var acknowledged: Set<String> = []
    private var live: [String: [SealedLiveItem]] = [:]
    private var liveCursor: Int64 = 0
    private var isDeleted = false
    private var isReleased = false
    private var faults: [PlannedFault] = []
    private var polls: [String: Int] = [:]
    private var waiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var nextWaiter = 0

    private static let devices: [String: Device] = Dictionary(
        uniqueKeysWithValues: Member.allCases.flatMap { member in
            DeviceKind.allCases.map { kind in
                (Fixture.token(member, kind).authorizationHeader, Device(member: member, kind: kind))
            }
        })

    init(clock: TestClock) {
        self.clock = clock
    }

    // MARK: What a test can do

    /// Lets the next requests go wrong whose method and path begin with `line`, for example `POST /v1/events`.
    func fail(_ line: String, _ fault: Fault, times count: Int = 1) {
        faults.append(PlannedFault(line: line, fault: fault, count: count))
    }

    func repair() {
        faults = []
    }

    /// Lets the delayed requests arrive.
    func release() {
        isReleased = true
        signalChange()
    }

    func deleteCouple() {
        isDeleted = true
        signalChange()
    }

    /// A new pairing was completed.
    func beginEpoch(_ epoch: Int) {
        self.epoch = epoch
    }

    /// Puts an entry into the log that no honest client would send.
    func insert(_ makeItem: @Sendable (Int64) -> LogItem) {
        log.append(makeItem(nextSeq))
        signalChange()
    }

    /// The server was restarted and has lost everything that is only kept in memory.
    func forgetLiveSessions() {
        live = [:]
        liveCursor = 0
        signalChange()
    }

    /// Puts a live item in front of the partner that was recorded or invented by somebody else.
    func insertLive(_ item: SealedLiveItem, session: String) {
        liveCursor += 1
        var item = item
        item.cursor = liveCursor
        live[session, default: []].append(item)
        signalChange()
    }

    func liveItems(_ session: String) -> [SealedLiveItem] { live[session] ?? [] }

    var events: [SealedEvent] {
        log.compactMap { item in
            if case .event(let event) = item { return event }
            return nil
        }
    }

    var receipts: [Receipt] {
        log.compactMap { item in
            if case .receipt(let receipt) = item { return receipt }
            return nil
        }
    }

    /// The requests whose method and path begin with `line`.
    func requests(_ line: String) -> [HTTPRequest] {
        requests.filter { $0.line.hasPrefix(line) }
    }

    /// Returns when the condition is true. It is checked after every request and every change.
    func waitUntil(_ condition: @Sendable (isolated FakeServer) -> Bool) async {
        while !condition(self), !Task.isCancelled { await waitForChange() }
    }

    // MARK: Requests

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        signalChange()
        let fault = takeFault(for: request.line)
        switch fault {
        case .delayed:
            while !isReleased {
                await waitForChange()
                try Task.checkCancellation()
            }
        case .lostRequest: throw ConnectionLost()
        case .status(let status, let code, let headers): return Self.failure(status, code, headers)
        case .lostAnswer, nil: break
        }
        let response = try await respond(to: request)
        if case .lostAnswer = fault { throw ConnectionLost() }
        return response
    }

    private func takeFault(for line: String) -> Fault? {
        guard let index = faults.firstIndex(where: { line.hasPrefix($0.line) }) else { return nil }
        faults[index].count -= 1
        let fault = faults[index].fault
        if faults[index].count == 0 { faults.remove(at: index) }
        return fault
    }

    private func respond(to request: HTTPRequest) async throws -> HTTPResponse {
        guard let device = Self.devices[request.headers["Authorization"] ?? ""] else {
            return Self.failure(401, "unauthorized")
        }
        guard !isDeleted else { return Self.failure(410, "unpaired") }
        let path = request.url.path.split(separator: "/").dropFirst().map(String.init)
        let body = request.body ?? Data()
        switch (request.method, path[0]) {
        case (.get, "couple"):
            let partnerDevices = DeviceKind.allCases.map { kind in
                CoupleInfo.Device(kind: kind, lastSeenAt: lastOpened[Device(member: device.member.partner, kind: kind)])
            }
            return try Self.ok(
                CoupleInfo(member: device.member, epoch: epoch, paired: true, partnerDevices: partnerDevices, now: now))
        case (.post, "events"):
            return try post(WireJSON.decode(PostEventRequest.self, from: body), from: device)
        case (.get, "events"):
            return try await poll(request.query, from: device)
        case (.put, "state"):
            return try put(Slot(rawValue: path[1])!, WireJSON.decode(PutStateRequest.self, from: body), from: device)
        case (.get, "state"):
            let since = Int64(request.query["since"]!)!
            return try Self.ok(
                StatePage(
                    rev: stateRev(for: device.member), slots: visibleStates(for: device.member).filter { $0.rev > since }))
        case (.delete, "state"):
            guard let at = request.query["at"].flatMap({ Int64($0) }) else { return Self.failure(400, "bad_request") }
            return try store(
                SealedState(
                    sender: device.member, slot: Slot(rawValue: path[1])!, rev: 0, epoch: epoch, at: Timestamp(at),
                    box: nil))
        case (.post, "live"):
            lastOpened[device] = now
            let message = try WireJSON.decode(PostLiveRequest.self, from: body)
            if let refusal = refusal(of: message.epoch) { return refusal }
            insertLive(
                SealedLiveItem(
                    cursor: 0, sender: device.member, n: message.n, epoch: message.epoch, box: message.box, at: now),
                session: path[1])
            return HTTPResponse(status: 204)
        case (.get, "live"):
            return try await pollLive(path[1], request.query, from: device)
        default:
            return Self.failure(404, "not_found")
        }
    }

    private var now: Timestamp { clock.now() }

    private var nextSeq: Int64 { (log.last?.seq ?? 0) + 1 }

    private func post(_ request: PostEventRequest, from device: Device) throws -> HTTPResponse {
        if let known = events.first(where: { $0.id == request.id }) {
            return try Self.ok(PostEventResponse(seq: known.seq))
        }
        if let refusal = refusal(of: request.epoch) { return refusal }
        if let later = request.later, later - now > WireLimits.maximumDelay { return Self.failure(400, "bad_request") }
        delays[request.id] = request.later
        let event = SealedEvent(
            seq: nextSeq, id: request.id, sender: device.member, epoch: request.epoch, notify: request.notify,
            box: request.box, at: now)
        log.append(.event(event))
        signalChange()
        return try Self.ok(PostEventResponse(seq: event.seq))
    }

    private func poll(_ query: [String: String], from device: Device) async throws -> HTTPResponse {
        let after = Int64(query["after"]!)!
        let member = device.member
        // Whoever only looks has not received anything, does not wait and does not count as an open app.
        if query["peek"] != "1" {
            lastOpened[device] = now
            for event in events where event.seq <= after && event.sender != member {
                guard acknowledged.insert(event.id).inserted else { continue }
                log.append(.receipt(Receipt(seq: nextSeq, eventId: event.id, device: device.kind, at: now)))
                signalChange()
            }
            let knownRev = query["stateRev"].flatMap { Int64($0) }
            try await wait(query, name: "events \(device)") {
                $0.nextSeq > after + 1 || (knownRev != nil && knownRev != $0.stateRev(for: member))
            }
            guard !isDeleted else { return Self.failure(410, "unpaired") }
        }
        let items = log.filter { $0.seq > after }.prefix(Int(query["limit"]!)!)
        return try Self.ok(
            EventsPage(items: Array(items), latest: nextSeq - 1, stateRev: stateRev(for: member), now: now))
    }

    /// Content must be encrypted with the current key.
    private func refusal(of epoch: Int) -> HTTPResponse? {
        guard epoch != self.epoch else { return nil }
        return epoch < self.epoch ? Self.failure(409, "stale_epoch") : Self.failure(400, "bad_request")
    }

    private func put(_ slot: Slot, _ request: PutStateRequest, from device: Device) throws -> HTTPResponse {
        if let refusal = refusal(of: request.epoch) { return refusal }
        if [.health, .trend, .location, .cycle].contains(slot) {
            guard let used = request.settings else { return Self.failure(400, "bad_request") }
            guard let settings = states["\(device.member.rawValue)-settings"], !settings.isDeleted, settings.at <= used
            else { return Self.failure(409, "stale_settings") }
        }
        return try store(
            SealedState(
                sender: device.member, slot: slot, rev: 0, epoch: request.epoch, at: request.at, box: request.box))
    }

    /// Stores a value, or the time of its deletion, unless there is a later one already.
    private func store(_ state: SealedState) throws -> HTTPResponse {
        var state = state
        state.at = min(state.at, now + 60_000)
        if states[state.storageKey].map({ $0.at <= state.at }) ?? true {
            state.rev = Int64(history.count) + 1
            states[state.storageKey] = state
            history.append(state)
            signalChange()
        }
        return try Self.ok(PutStateResponse(rev: stateRev(for: state.sender)))
    }

    /// Nobody gets to know what the partner has switched off.
    private func visibleStates(for member: Member) -> [SealedState] {
        states.values.filter { $0.slot != .settings || $0.sender == member }
    }

    private func stateRev(for member: Member) -> Int64 {
        visibleStates(for: member).map(\.rev).max() ?? 0
    }

    private func pollLive(_ session: String, _ query: [String: String], from device: Device) async throws -> HTTPResponse {
        lastOpened[device] = now
        let after = Int64(query["after"]!)!
        func newItems(_ server: isolated FakeServer) -> [SealedLiveItem] {
            // A cursor from before a restart means nothing any more.
            let begin = after > server.liveCursor ? 0 : after
            return server.liveItems(session).filter { $0.cursor > begin && $0.sender != device.member }
        }
        try await wait(query, name: "live \(device)") { !newItems($0).isEmpty || after > $0.liveCursor }
        return try Self.ok(LivePage(items: newItems(self), cursor: liveCursor, now: now))
    }

    /// Waits for news, unless the client does not want to wait or a newer request of the same device takes over.
    private func wait(
        _ query: [String: String], name: String, for hasNews: (isolated FakeServer) -> Bool
    ) async throws {
        polls[name, default: 0] += 1
        let number = polls[name]
        signalChange()
        while query["wait"] != "0", !hasNews(self), polls[name] == number, !isDeleted {
            await waitForChange()
            try Task.checkCancellation()
        }
    }

    // MARK: Waiting

    private func signalChange() {
        let continuations = waiters.values
        waiters = [:]
        for continuation in continuations { continuation.resume() }
    }

    private func waitForChange() async {
        let id = nextWaiter
        nextWaiter += 1
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume() } else { waiters[id] = continuation }
            }
        } onCancel: {
            Task { await self.stopWaiting(id) }
        }
    }

    private func stopWaiting(_ id: Int) {
        waiters.removeValue(forKey: id)?.resume()
    }

    // MARK: Answers

    private static func ok(_ content: some Encodable) throws -> HTTPResponse {
        HTTPResponse(status: 200, body: try WireJSON.encode(content))
    }

    private static func failure(_ status: Int, _ code: String, _ headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(
            status: status, headers: headers, body: Data(#"{"error":{"code":"\#(code)","message":""}}"#.utf8))
    }
}
