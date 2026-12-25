import Foundation

/// Keeps this device in step with the server: receives events and state values, and sends its own.
///
/// ```swift
/// let engine = SyncEngine(api: api, member: .a, keys: keys, store: FileSyncStore(folder: folder))
/// Task { for await update in await engine.updates() { model.handle(update) } }
/// await engine.start()
/// let touch = try await engine.send(.touch(TouchBody(pattern: pattern)))
/// model.showSent(arrivingLater: touch.quietUntil)
/// ```
///
/// When the app goes to the background, call `flush()` within the time that the system still grants, and then
/// `stop()`. Without `flush()` a touch that is just being sent would wait for the next `start()`. A running engine
/// keeps itself alive.
///
/// The loop and `catchUp(_:)` in `.commit` mode tell the server that the app is open right now. Whatever is woken in
/// the background must therefore use `catchUp(.peek)` and `flush()`: the app itself, extensions and widgets.
///
/// Only one process may run the loop or use `.commit` for a pair. An extension that shares a `FileSyncStore` with the
/// app may use `.peek`, `send(_:)`, `share(_:)` and `flush()`. What it could not send, the app sends with its next
/// `start()`, `wake()`, `flush()` or `catchUp(_:)`.
public actor SyncEngine {
    /// Numbers that rarely need a change.
    public struct Settings: Sendable, Hashable {
        /// Long polls of 25 seconds, and short ones of 3 seconds where long ones do not work.
        public var polling = PollPolicy()
        /// Pauses after failed requests: from about 1 second up to 1 minute.
        public var backoff = Backoff()
        /// Log entries per request.
        public var pageLimit = 50
        /// Requests for log entries in one `catchUp(_:)`.
        public var pagesPerCatchUp = 10

        public init() {}
    }

    /// The independent loops. A failure or a slow answer in one of them does not hold up the others.
    private enum Lane: Hashable, CaseIterable {
        case poll, fetchStates, sendEvents, sendStates
    }

    private struct Pause {
        let task: Task<Void, Never>
        let endsWhenOnline: Bool
    }

    /// One step of a sending lane.
    private enum Job {
        case deliver(OutboxItem)
        case correct(StateCorrection)
    }

    private let api: CoupleAPI
    private let member: Member
    private let store: any SyncStore
    private let lastSavedSeq: Int64?
    private let clock: any CoupleClock
    private let random: any RandomSource
    private let settings: Settings

    private var keys: KeyRing
    private var reader: LogReader
    private var known = KnownStates()
    private var outbox = Outbox()
    private var loading: Task<Stored, Never>?
    private var isLoaded = false
    /// The store still holds the data of an earlier pair. It is cleared before the first write.
    private var hasLeftovers = false

    private var isRunning = false
    private var isUnpaired = false
    /// The current task of each loop. A loop that has nothing to do removes itself.
    private var runners: [Lane: Task<Void, Never>] = [:]
    private var pauses: [Lane: Pause] = [:]
    private var backoffs: [Lane: Backoff] = [:]
    private var polling: PollPolicy
    /// The newest state revision that the server has mentioned, and the one that was last asked for.
    private var announcedStateRev: Int64 = 0
    private var fetchedStateRev: Int64 = 0
    /// The time of the last value that was sent for each slot, so that the server never takes a newer one for older.
    private var lastStateTimes: [Slot: Timestamp] = [:]
    /// An extension may have left items in the store since it was read.
    private var mayHaveNewItems = false
    private var listeners = Broadcaster<SyncUpdate>()

    /// What the connection is doing right now. Changes are also part of `updates()`.
    public private(set) var status = ConnectionStatus.stopped

    /// The estimated difference between the clocks of the server and this device.
    public private(set) var serverClock = ServerClock()

    /// Set while the pair has a newer key than this device. Everything rests until `update(keys:)` brings it.
    public private(set) var missingEpoch: Int?

    /// - Parameters:
    ///   - api: A client with the credential of this device.
    ///   - keys: The current shared key.
    ///   - olderKeys: The keys from before a new pairing, if they are still known. They open older entries, and
    ///     own state values that only they can open are sealed again with the current key.
    ///   - store: Where the position and the outbox live.
    ///   - lastSavedSeq: The highest `ReceivedEvent.seq` in the app's own history. The engine then delivers
    ///     everything after it once more, so that a crash between receiving and saving loses nothing.
    public init(
        api: CoupleAPI, member: Member, keys: CoupleKeys, olderKeys: [CoupleKeys] = [], store: any SyncStore,
        resumingAfter lastSavedSeq: Int64? = nil, clock: any CoupleClock = SystemCoupleClock(),
        random: any RandomSource = SystemRandomSource(), settings: Settings = Settings()
    ) {
        self.api = api
        self.member = member
        self.keys = KeyRing(current: keys, older: olderKeys)
        self.store = store
        self.lastSavedSeq = lastSavedSeq.map { max(0, $0) }
        self.clock = clock
        self.random = random
        self.settings = settings
        polling = settings.polling
        reader = LogReader(member: member, position: SyncPosition(coupleId: keys.coupleId))
    }

    deinit {
        listeners.finish()
    }

    // MARK: - Updates

    /// A new stream of updates. It begins with the current status.
    ///
    /// Every call returns an independent stream, so a view can subscribe again after its task was cancelled.
    /// Updates that arrive while nobody listens are kept for the next listener.
    public func updates() -> AsyncStream<SyncUpdate> {
        listeners.makeStream(startingWith: [.status(status)]) { [weak self] id in
            Task { [weak self] in await self?.removeListener(id) }
        }
    }

    private func removeListener(_ id: Int) {
        listeners.remove(id)
    }

    private func setStatus(_ new: ConnectionStatus) {
        guard new != status else { return }
        status = new
        // A later listener starts with the status of that moment, so there is nothing to keep.
        listeners.send(.status(new), isKept: false)
    }

    // MARK: - Running

    /// Starts receiving and sending. Does the same as `wake()` when the engine is running already.
    public func start() {
        guard !isUnpaired else { return }
        guard !isRunning else { return wake() }
        isRunning = true
        polling = settings.polling
        backoffs = [:]
        mayHaveNewItems = isLoaded
        launchAll()
    }

    /// Stops all requests. Unsent items stay in the store.
    public func stop() {
        isRunning = false
        cancelRunners()
        setStatus(.stopped)
    }

    /// Tries again at once instead of waiting for the next attempt. Call it when the app becomes active or the
    /// network changes: a request from before may be dead without anyone noticing.
    public func wake() {
        guard isRunning else { return }
        backoffs = [:]
        mayHaveNewItems = isLoaded
        polling.probe()
        runners.removeValue(forKey: .poll)?.cancel()
        endPauses()
        launchAll()
    }

    /// Continues with a new key after a new pairing. Waiting items and the own state values are encrypted again
    /// with it, because the new phone of the partner knows no other key.
    public func update(keys newKeys: CoupleKeys) {
        guard newKeys != keys.current else { return }
        keys.replaceCurrent(with: newKeys)
        if let epoch = missingEpoch, newKeys.epoch >= epoch { missingEpoch = nil }
        guard isRunning else { return }
        cancelRunners()
        launchAll()
    }

    private func launchAll() {
        for lane in Lane.allCases { launch(lane) }
    }

    private func launch(_ lane: Lane) {
        guard isRunning, runners[lane] == nil else { return }
        runners[lane] = Task {
            await self.load()
            guard !Task.isCancelled else { return }
            switch lane {
            case .poll: await self.runPolling()
            case .fetchStates: await self.runStateFetching()
            case .sendEvents, .sendStates: await self.runSending(lane)
            }
        }
    }

    /// A loop calls this when it finds nothing to do. There must be no `await` between finding that out and
    /// calling this. Then new work always starts a new runner, and none is forgotten.
    private func finish(_ lane: Lane) {
        guard !Task.isCancelled else { return }
        runners[lane] = nil
    }

    private func cancelRunners() {
        for runner in runners.values { runner.cancel() }
        runners = [:]
        endPauses()
    }

    private func endPauses() {
        for pause in pauses.values { pause.task.cancel() }
        pauses = [:]
    }

    // MARK: - Receiving

    private func runPolling() async {
        if case .online = status {} else { setStatus(.connecting) }
        var idleBackoff = Backoff(first: 1, maximum: 10)
        while !Task.isCancelled, missingEpoch == nil {
            let wait = polling.nextWait
            let began = clock.uptime()
            let seq = reader.position.seq
            let stateRev = announcedStateRev
            do throws(APIError) {
                let page = try await fetchEvents(after: seq, wait: wait, stateRev: stateRev)
                guard !Task.isCancelled else { return }
                let elapsed = clock.uptime() - began
                polling.succeeded(wait: wait, elapsed: elapsed)
                noteSuccess(in: .poll)
                setStatus(.online(polling.mode))
                if page.stateRev != announcedStateRev {
                    announcedStateRev = page.stateRev
                    launch(.fetchStates)
                }
                await handle(page)
                let hasNews = page.stateRev != stateRev || page.items.contains { $0.seq > seq }
                if hasNews || wait == 0 || elapsed >= .seconds(wait) / 2 {
                    // Ask again at once: `after` in the next request is what confirms these events.
                    idleBackoff.reset()
                } else {
                    // The server ended the wait early, for example because another request took over.
                    // Without a pause, two of them could chase each other all day.
                    await pause(.poll, for: idleBackoff.next(using: random), endsWhenOnline: false)
                }
            } catch {
                guard !Task.isCancelled else { return }
                polling.failed(wait: wait)
                guard await recover(from: error, in: .poll) else { return }
            }
        }
        finish(.poll)
    }

    private func runStateFetching() async {
        while !Task.isCancelled, missingEpoch == nil, fetchedStateRev != announcedStateRev {
            let target = announcedStateRev
            do throws(APIError) {
                let page = try await fetchStates(since: reader.position.stateRev)
                guard !Task.isCancelled else { return }
                noteSuccess(in: .fetchStates)
                fetchedStateRev = target
                await handle(page)
            } catch {
                guard !Task.isCancelled, await recover(from: error, in: .fetchStates) else { return }
            }
        }
        finish(.fetchStates)
    }

    private func fetchEvents(after seq: Int64, wait: Int, stateRev: Int64?) async throws(APIError) -> EventsPage {
        let sent = clock.now()
        let page = try await api.events(after: seq, wait: wait, limit: settings.pageLimit, stateRev: stateRev)
        serverClock.record(sent: sent, received: clock.now(), serverTime: page.now)
        return page
    }

    private func peekEvents(after seq: Int64) async throws(APIError) -> EventsPage {
        let sent = clock.now()
        let page = try await api.peekEvents(after: seq, limit: settings.pageLimit)
        serverClock.record(sent: sent, received: clock.now(), serverTime: page.now)
        return page
    }

    private func fetchStates(since rev: Int64) async throws(APIError) -> StatePage {
        let page = try await api.state(since: rev)
        known.take(page, since: rev)
        return page
    }

    private func fetchCouple() async throws(APIError) -> CoupleInfo {
        let sent = clock.now()
        let info = try await api.couple()
        serverClock.record(sent: sent, received: clock.now(), serverTime: info.now)
        return info
    }

    /// Takes in a page of the log. The listeners get the updates before anything else can happen, so the order
    /// is the same for everyone.
    @discardableResult
    private func handle(_ page: EventsPage, isKept: Bool = true) async -> [SyncUpdate] {
        let before = reader.position
        let reading = reader.read(page, with: keys)
        for update in reading.updates { listeners.send(update, isKept: isKept) }
        if let epoch = reading.missingEpoch { requireKey(epoch) }
        if reader.position != before { await savePosition() }
        return reading.updates
    }

    /// Takes in a page of state values.
    @discardableResult
    private func handle(_ page: StatePage, isKept: Bool = true) async -> [SyncUpdate] {
        let before = reader.position
        let reading = reader.read(page, with: keys)
        let after = reader.position
        for update in reading.updates { listeners.send(update, isKept: isKept) }
        if let epoch = reading.missingEpoch {
            requireKey(epoch)
        } else if page.rev >= announcedStateRev {
            announcedStateRev = page.rev
            fetchedStateRev = page.rev
        }
        let changes = page.slots.filter { $0.rev > before.stateRev && $0.rev <= after.stateRev }
        if !changes.isEmpty { await save { try await store.saveStates(changes) } }
        if after != before { await savePosition() }
        // Own values may have to be corrected now.
        launch(.sendStates)
        return reading.updates
    }

    // MARK: - Sending events

    /// Queues an event and returns at once. A running engine sends it right away; otherwise it waits for `start()`,
    /// `flush()` or `catchUp(_:)`. The result comes later as `.sent` or `.notSent`.
    ///
    /// During the quiet hours of the partner the server holds the notification back. The engine takes care of that by
    /// itself, and the answer contains the time until when. Two kinds of events are special:
    ///
    /// - An invitation (`.live`) makes no sense in the morning. In quiet hours it is only sent when the partner has the
    ///   app open right now, without a notification. Otherwise this throws `SendError.quietHours`.
    /// - `.alert` and `.arrive` are given up as `.notShared` when the person does not share alerts or the location.
    ///
    /// - Parameters:
    ///   - notify: How to announce it. Leave it out for the kind that belongs to the type of event.
    ///   - validity: Give up when it could not be sent within this time. Invitations to live sessions get two
    ///     minutes if nothing is given, everything else waits as long as it takes.
    @discardableResult
    public func send(
        _ body: EventBody, notify: NotifyKind? = nil, id: String = WireID.uuid(), validity: Duration? = nil
    ) async throws(SendError) -> OutgoingEvent {
        guard var notify = notify ?? body.defaultNotify else { throw .unusable(.unreadableContent) }
        await load()
        if case .live = body { notify = try await announcement(ofInvitation: notify) }
        let now = clock.now()
        let event = CoupleEvent(at: serverClock.serverTime(at: now), body: body)
        let box: String
        do throws(CoupleCryptoError) {
            box = try keys.current.seal(event, id: id, from: member)
        } catch {
            throw .unusable(error)
        }
        let quietEnd = notify.respectsQuietHours ? partnerQuietEnd : nil
        await enqueue(
            OutboxItem(
                id: id, order: outbox.nextOrder(at: now), epoch: keys.current.epoch,
                content: .event(notify: notify, box: box),
                expiresAt: (validity ?? body.defaultValidity).map { now + $0.wholeMilliseconds }))
        return OutgoingEvent(id: id, quietUntil: quietEnd)
    }

    /// When the partner's quiet hours end, in server time. nil when they have none at the moment.
    private var partnerQuietEnd: Timestamp? {
        guard let state = known[.profile, member.partner], case .profile(let profile)? = keys.body(of: state)
        else { return nil }
        let now = serverClock.serverTime(at: clock.now())
        // Quiet hours of almost a whole day can be longer than the server allows. The minute is for its clock.
        return profile.quietEnd(at: now).map { min($0, now + WireLimits.maximumDelay - 60_000) }
    }

    /// Whoever sleeps must not be woken by an invitation. It would mean nothing in the morning either.
    private func announcement(ofInvitation notify: NotifyKind) async throws(SendError) -> NotifyKind {
        guard partnerQuietEnd != nil else { return notify }
        var isActive = false
        do throws(APIError) {
            isActive = try await fetchCouple().isPartnerActive
        } catch {
            // Without an answer nobody knows whether the app is open.
            await stopIfNecessary(error)
        }
        // The answer may have corrected the clock.
        guard let end = partnerQuietEnd else { return notify }
        guard isActive else { throw .quietHours(until: end) }
        return .silent
    }

    /// Posts an event. What depends on the time is decided here and not in `send(_:)`, because the event may have been
    /// waiting for the network for hours.
    private func post(
        _ id: String, _ notify: NotifyKind, _ box: String, epoch: Int
    ) async throws(APIError) -> SyncUpdate {
        let body = try? keys.current.openEvent(box, id: id, from: member, epoch: epoch).body
        if let item = body?.sharingItem {
            // The server cannot refuse this one, because it does not know what an event contains.
            try await refreshStates()
            guard currentSharing.items.contains(item) else { return .notSent(id: id, reason: .notShared) }
        }
        var notify = notify
        var later: Timestamp?
        if notify.respectsQuietHours, partnerQuietEnd != nil {
            // A wrong clock would hold the event back without a reason.
            if !serverClock.isKnown { _ = try await fetchCouple() }
            later = partnerQuietEnd
            if later != nil, case .live? = body {
                // The quiet hours have begun while the invitation was waiting.
                notify = .silent
                later = nil
            }
        }
        let answer = try await api.postEvent(
            PostEventRequest(id: id, epoch: epoch, notify: notify, later: later, box: box))
        return .sent(id: id, seq: answer.seq, quietUntil: later)
    }

    // MARK: - Sending state values

    /// Queues a new version of a state value. It replaces an older version that is still waiting.
    ///
    /// Always pass everything that is known. What is switched off (`setSharing(_:of:)`) is left out just before the
    /// value is sent, and when nothing remains, nothing is sent. If a switch was moved on the other own device, the
    /// server refuses the value, and it is made again with the new settings.
    ///
    /// `health` exists once per person. When phone and watch both measure, combine the values with the last
    /// `.ownState` first (`HealthSnapshot.merged(with:sharing:)`).
    public func share(_ state: StateBody) async throws(CoupleCryptoError) {
        await load()
        if case .settings(let new) = state {
            let old = currentSharing.items
            return try await changeSharing(on: new.items.subtracting(old), off: old.subtracting(new.items))
        }
        let now = clock.now()
        let box = try keys.current.seal(state, from: member)
        await enqueue(
            OutboxItem(
                id: OutboxItem.id(for: state.slot), order: outbox.nextOrder(at: now), epoch: keys.current.epoch,
                content: .putState(slot: state.slot, writtenAt: now, box: box)))
    }

    /// Queues the deletion of an own state value, for example to have no mood at all. It also replaces a version that
    /// is still waiting, and it is repeated until the server has confirmed it.
    ///
    /// This does not switch anything off: the next `share(_:)` brings the value back. See `setSharing(_:of:)`.
    public func removeState(_ slot: Slot) async {
        await load()
        guard slot != .settings else {
            // A person without settings shares nothing, so everything has to be switched off properly.
            try? await changeSharing(on: [], off: currentSharing.items)
            return
        }
        let now = clock.now()
        await enqueue(
            OutboxItem(
                id: OutboxItem.id(for: slot), order: outbox.nextOrder(at: now), epoch: keys.current.epoch,
                content: .deleteState(slot: slot, writtenAt: now)))
    }

    /// Switches items on or off for the partner. This one call does everything that is needed, in the right order:
    ///
    /// 1. The new settings go to the server first. From then on it refuses every value that any device has made with
    ///    the old ones.
    /// 2. What is switched off disappears from the values that are on the server already: `health` and `trend` are
    ///    replaced, `location` and `cycle` are deleted.
    ///
    /// It is repeated until all of that is done, also after a restart. Switches that were moved on the other own device
    /// in the meantime stay as they are.
    ///
    /// Something that is switched on has no value on the server yet. Call `share(_:)` for it afterwards.
    public func setSharing(_ isOn: Bool, of items: Set<SharingItem>) async throws(CoupleCryptoError) {
        await load()
        try await changeSharing(on: isOn ? items : [], off: isOn ? [] : items)
    }

    /// What this person shares, including switches that the server has not heard of yet. In the beginning nothing.
    public var sharing: SharingSettings {
        get async {
            await load()
            return currentSharing
        }
    }

    private var currentSharing: SharingSettings {
        let settings = known.settings(of: member, with: keys)?.settings ?? SharingSettings()
        return waitingSharingChange?.applied(to: settings) ?? settings
    }

    private var waitingSharingChange: SharingChange? {
        guard let item = outbox.sharingChange, case .changeSharing(_, let box) = item.content else { return nil }
        return sharingChange(in: box, epoch: item.epoch)
    }

    private func sharingChange(in box: String, epoch: Int) -> SharingChange? {
        guard let keys = keys[epoch],
            let content = try? keys.openText(box, as: .state(.settings), from: member, epoch: epoch)
        else { return nil }
        return try? WireJSON.decode(SharingChange.self, from: content)
    }

    private func changeSharing(on: Set<SharingItem>, off: Set<SharingItem>) async throws(CoupleCryptoError) {
        var change = waitingSharingChange ?? SharingChange()
        change.turn(true, on)
        change.turn(false, off)
        guard let content = try? WireJSON.encode(change) else { throw .unreadableContent }
        let now = clock.now()
        await enqueue(
            OutboxItem(
                id: OutboxItem.id(for: .settings), order: outbox.nextOrder(at: now), epoch: keys.current.epoch,
                content: .changeSharing(
                    writtenAt: now, box: try keys.current.sealText(content, as: .state(.settings), from: member))))
    }

    /// Does everything that `setSharing(_:of:)` promises. Every part can be repeated without harm.
    private func apply(_ change: SharingChange, writtenAt: Timestamp) async throws(APIError) {
        let time = try await serverTime(of: writtenAt, in: .settings)
        for _ in 0..<3 {
            // The settings may have been changed on the other own device, even a moment ago.
            try await refreshStates()
            let stored = known[.settings, member]
            let old = known.settings(of: member, with: keys)?.settings
            let isOutdated = stored.map { $0.at > time } ?? false
            let new = change.applied(to: old ?? SharingSettings(), isOutdated: isOutdated)
            guard new != old else {
                while let correction = known.correction(for: member, with: keys, removingUnreadable: true) {
                    try await apply(correction)
                }
                return
            }
            let current = keys.current
            guard let box = try? current.seal(.settings(new), from: member) else {
                throw .badRequest("The settings cannot be encrypted")
            }
            let at = max(time, (stored?.at ?? 0) + 1)
            _ = try await api.putState(.settings, PutStateRequest(epoch: current.epoch, at: at, box: box))
            // The next round asks for them again: what counts is the time that the server has given to them.
        }
        // Two devices keep contradicting each other. Try again a little later.
        throw .staleSettings
    }

    /// Writes an own value again, or deletes it.
    private func apply(_ correction: StateCorrection) async throws(APIError) {
        do throws(APIError) {
            guard let content = correction.content else {
                return try await delete(correction.slot, at: correction.at)
            }
            let current = keys.current
            guard let box = try? current.sealText(content, as: .state(correction.slot), from: member) else {
                throw .badRequest("The value cannot be encrypted")
            }
            try await put(correction.slot, box, epoch: current.epoch, at: correction.at)
        } catch {
            guard error.advice == .never else { throw error }
            // The server does not want it, and that will not change.
            known.forget(correction.slot, of: member)
        }
    }

    /// Sends what may be shared of a value. The outbox keeps the complete one until that has worked, so nothing gets
    /// lost when the settings change in between.
    private func putShared(
        _ slot: Slot, _ box: String, epoch: Int, writtenAt: Timestamp
    ) async throws(APIError) {
        let current = keys.current
        guard let content = try? current.openText(box, as: .state(slot), from: member, epoch: epoch),
            let body = try? StateBody(slot: slot, plaintext: content)
        else { throw .badRequest("The value cannot be read") }
        func sharedPart() -> StateBody? {
            known.settings(of: member, with: keys).flatMap { body.limited(to: $0.settings) }
        }
        // It may have been switched on elsewhere, so do not rely on what is known here.
        if sharedPart() == nil { try await refreshStates() }
        let at = try await serverTime(of: writtenAt, in: slot)
        guard let shared = sharedPart() else { return }
        guard let box = try? current.seal(shared, from: member) else {
            throw .badRequest("The value cannot be encrypted")
        }
        try await put(slot, box, epoch: epoch, at: at)
    }

    private func put(_ slot: Slot, _ box: String, epoch: Int, at time: Timestamp) async throws(APIError) {
        let settings = slot.followsSettings ? known.settings(of: member, with: keys)?.at : nil
        _ = try await api.putState(slot, PutStateRequest(epoch: epoch, at: time, settings: settings, box: box))
        known.note(SealedState(sender: member, slot: slot, rev: 0, epoch: epoch, at: time, box: box))
    }

    private func delete(_ slot: Slot, at time: Timestamp) async throws(APIError) {
        do throws(APIError) {
            try await api.deleteState(slot, at: time)
        } catch {
            // Nothing to delete is as good as deleted.
            guard case .notFound = error else { throw error }
        }
        known.note(
            SealedState(sender: member, slot: slot, rev: 0, epoch: keys.current.epoch, at: time, box: nil))
    }

    /// The server keeps the value with the latest time. A device whose clock is ahead would therefore block all
    /// later values, so nothing is sent before the difference to the server is known.
    private func serverTime(of deviceTime: Timestamp, in slot: Slot) async throws(APIError) -> Timestamp {
        if !serverClock.isKnown { _ = try await fetchCouple() }
        let time = max(serverClock.serverTime(at: deviceTime), (lastStateTimes[slot] ?? 0) + 1)
        lastStateTimes[slot] = time
        return time
    }

    /// Asks for the newest state values, without telling anybody: the loop or the next `catchUp(_:)` reports them.
    private func refreshStates() async throws(APIError) {
        let page = try await fetchStates(since: known.rev)
        // Somebody writes with a newer key already.
        guard page.slots.allSatisfy({ $0.isDeleted || $0.epoch <= keys.current.epoch }) else { throw .staleEpoch }
    }

    // MARK: - Outbox

    /// The number of items that are still waiting.
    public var unsentCount: Int {
        get async {
            await load()
            return outbox.items.count
        }
    }

    /// Tries to send everything that is waiting right now, whether the engine is running or not, and returns the
    /// number of items that are left. For App Intents and extensions, which must not end before a touch is out.
    @discardableResult
    public func flush() async -> Int {
        await loadNewItems()
        await sendOnce()
        return outbox.items.count
    }

    private func enqueue(_ item: OutboxItem) async {
        guard !isUnpaired else { return }
        outbox.insert(item)
        await save { try await store.saveOutboxItem(item) }
        // A running loop may have sent it while it was being saved.
        if !outbox.contains(item) { await save { try await store.removeOutboxItem(item) } }
        launch(item.isEvent ? .sendEvents : .sendStates)
    }

    /// What a sending lane has to do next. nil when it can rest.
    private func nextJob(in lane: Lane) -> Job? {
        guard lane == .sendStates else { return outbox.firstEvent.map { .deliver($0) } }
        // Something that is switched off must disappear before anything else happens.
        if outbox.sharingChange == nil, let correction = known.correction(for: member, with: keys) {
            return .correct(correction)
        }
        return outbox.firstState.map { .deliver($0) }
    }

    private func runSending(_ lane: Lane) async {
        while !Task.isCancelled, missingEpoch == nil {
            if mayHaveNewItems {
                await loadNewItems()
                continue
            }
            guard let job = nextJob(in: lane) else { break }
            if let error = await perform(job) {
                guard !Task.isCancelled, await recover(from: error, in: lane) else { return }
            }
        }
        finish(lane)
    }

    private func sendOnce() async {
        for lane in [Lane.sendEvents, .sendStates] {
            while missingEpoch == nil, let job = nextJob(in: lane) {
                guard let error = await perform(job) else { continue }
                await stopIfNecessary(error)
                break
            }
        }
    }

    /// Returns an error when the job has to be tried again later.
    ///
    /// `flush()` and a running loop may do the same twice. The server recognises it.
    private func perform(_ job: Job) async -> APIError? {
        switch job {
        case .deliver(let item):
            return await deliver(item)
        case .correct(let correction):
            let epoch = keys.current.epoch
            do throws(APIError) {
                try await apply(correction)
                noteSuccess(in: .sendStates)
                return nil
            } catch {
                return await prepareRepetition(after: error, epoch: epoch)
            }
        }
    }

    /// Sends one item, or gives it up for good.
    private func deliver(_ item: OutboxItem) async -> APIError? {
        if let expiresAt = item.expiresAt, expiresAt <= clock.now() {
            await complete(item, .notSent(id: item.id, reason: .expired))
            return nil
        }
        guard let sealed = item.sealed(for: keys, by: member) else {
            await complete(item, .notSent(id: item.id, reason: .keyChanged))
            return nil
        }
        do throws(APIError) {
            var outcome: SyncUpdate?
            switch sealed.content {
            case .event(let notify, let box):
                outcome = try await post(sealed.id, notify, box, epoch: sealed.epoch)
            case .putState(let slot, let writtenAt, let box) where slot.followsSettings:
                try await putShared(slot, box, epoch: sealed.epoch, writtenAt: writtenAt)
            case .putState(let slot, let writtenAt, let box):
                let time = try await serverTime(of: writtenAt, in: slot)
                try await put(slot, box, epoch: sealed.epoch, at: time)
            case .deleteState(let slot, let writtenAt):
                let time = try await serverTime(of: writtenAt, in: slot)
                try await delete(slot, at: time)
            case .changeSharing(let writtenAt, let box):
                guard let change = sharingChange(in: box, epoch: sealed.epoch) else { break }
                try await apply(change, writtenAt: writtenAt)
            }
            noteSuccess(in: item.isEvent ? .sendEvents : .sendStates)
            await complete(item, outcome)
            return nil
        } catch {
            guard error.advice == .never else { return await prepareRepetition(after: error, epoch: sealed.epoch) }
            await complete(item, .notSent(id: item.id, reason: .rejected(error)))
            return nil
        }
    }

    /// Some errors need more than time. Returns nil when the job can be repeated at once.
    ///
    /// - Parameter epoch: The epoch of the key that sealed what was refused.
    private func prepareRepetition(after error: APIError, epoch: Int) async -> APIError? {
        switch error.advice {
        case .renewKey:
            // Unless the new key has arrived in the meantime, everything has to wait for it.
            if epoch == keys.current.epoch { requireKey(epoch + 1) }
            return nil
        case .renewSettings:
            let before = known[.settings, member]?.at
            do throws(APIError) { try await refreshStates() } catch { return error }
            return known[.settings, member]?.at == before ? error : nil
        case .never, .backoff, .after, .pairAgain, .wipe:
            return error
        }
    }

    /// Removes an item for good and reports the outcome, unless a newer version has taken its place.
    private func complete(_ item: OutboxItem, _ outcome: SyncUpdate?) async {
        guard outbox.remove(item) else { return }
        if let outcome { listeners.send(outcome) }
        await save { try await store.removeOutboxItem(item) }
    }

    // MARK: - One pass

    /// Fetches everything new once, without starting the loop.
    ///
    /// In `.commit` mode the updates also go to the current listeners, and the outbox is sent. That is only for an app
    /// that is on the screen. In the background use `.peek`, also in the app itself: it returns the same updates, but
    /// the loop still delivers them later, and the partner gets no receipts. A notification extension reports what it
    /// has shown with `CoupleAPI.postReceipts(ids:)`. What is waiting in the outbox leaves with `flush()`.
    ///
    /// Throws only when nothing at all could be fetched. A pass that was interrupted later is just not complete.
    public func catchUp(_ mode: CatchUpMode = .commit) async throws(APIError) -> CatchUp {
        await load()
        var result = CatchUp(updates: [], isComplete: false, unsentCount: 0)
        var preview = reader
        pages: for number in 1...max(1, settings.pagesPerCatchUp) {
            do throws(APIError) {
                // The loop may be running as well, so `.commit` always continues from the shared position.
                let position = mode == .commit ? reader.position : preview.position
                let page: EventsPage
                switch mode {
                case .commit: page = try await fetchEvents(after: position.seq, wait: 0, stateRev: nil)
                case .peek: page = try await peekEvents(after: position.seq)
                }
                var states: StatePage?
                if page.stateRev != position.stateRev { states = try await fetchStates(since: position.stateRev) }

                var isBlocked = false
                switch mode {
                case .commit:
                    result.updates += await handle(page, isKept: false)
                    if let states { result.updates += await handle(states, isKept: false) }
                    isBlocked = missingEpoch != nil
                case .peek:
                    let events = preview.read(page, with: keys)
                    result.updates += events.updates
                    isBlocked = events.missingEpoch != nil
                    if let states { result.updates += preview.read(states, with: keys).updates }
                }
                guard !isBlocked else { break pages }
                let last = page.items.map(\.seq).max() ?? page.latest
                result.isComplete = page.items.count < settings.pageLimit || last >= page.latest
                if result.isComplete { break pages }
            } catch {
                if mode == .commit { await stopIfNecessary(error) }
                // The pages before this one do not come again, so the caller has to get them.
                guard number > 1 else { throw error }
                break pages
            }
        }
        if mode == .commit, !isRunning {
            await loadNewItems()
            await sendOnce()
        }
        result.unsentCount = outbox.items.count
        return result
    }

    // MARK: - Failures

    /// Waits as long as the error demands. Returns false when the loop has to end.
    private func recover(from error: APIError, in lane: Lane) async -> Bool {
        var backoff = backoffs[lane] ?? settings.backoff
        var length = backoff.next(using: random)
        backoffs[lane] = backoff
        var endsWhenOnline = false
        switch error.advice {
        case .pairAgain, .wipe:
            await stopIfNecessary(error)
            return false
        case .after(let seconds):
            // Never earlier than demanded, and not all devices in the same instant.
            length = .milliseconds(Milliseconds((seconds + min(seconds, 1) * random.nextFraction()) * 1000))
        case .backoff, .never, .renewKey, .renewSettings:
            if case .network = error { endsWhenOnline = true }
        }
        if lane == .poll { setStatus(.offline(nextAttempt: clock.now() + length.wholeMilliseconds)) }
        await pause(lane, for: length, endsWhenOnline: endsWhenOnline)
        return !Task.isCancelled
    }

    private func pause(_ lane: Lane, for duration: Duration, endsWhenOnline: Bool) async {
        let task = Task { [clock] in _ = try? await clock.sleep(for: duration) }
        pauses[lane] = Pause(task: task, endsWhenOnline: endsWhenOnline)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if !Task.isCancelled { pauses[lane] = nil }
    }

    /// An answer in one loop shows that the network is back, so the others need not wait any longer.
    private func noteSuccess(in lane: Lane) {
        backoffs[lane] = nil
        for (other, pause) in pauses where other != lane && pause.endsWhenOnline {
            backoffs[other] = nil
            pause.task.cancel()
        }
    }

    /// Ends everything after a 401 or a genuine 410.
    private func stopIfNecessary(_ error: APIError) async {
        switch error.advice {
        case .pairAgain:
            isRunning = false
            cancelRunners()
            setStatus(.needsPairing)
        case .wipe:
            guard !isUnpaired else { return }
            isUnpaired = true
            isRunning = false
            cancelRunners()
            outbox.removeAll()
            known = KnownStates()
            setStatus(.stopped)
            hasLeftovers = false
            await write { try await store.removeAll() }
            listeners.send(.unpaired)
        case .never, .backoff, .after, .renewKey, .renewSettings:
            break
        }
    }

    /// Rests until `update(keys:)` brings the key of this epoch or a later one.
    private func requireKey(_ epoch: Int) {
        let epoch = max(missingEpoch ?? 0, epoch)
        missingEpoch = epoch
        cancelRunners()
        if isRunning { setStatus(.needsKey(epoch: epoch)) }
    }

    // MARK: - Storage

    private struct Stored: Sendable {
        var position: SyncPosition?
        var outbox: [OutboxItem] = []
        var states: [SealedState] = []
        var failure: String?
    }

    /// Reads the store once. Everything that touches the position or the outbox waits for it.
    private func load() async {
        guard !isLoaded else { return }
        let task = loading ?? Task { [store] in await Self.read(store) }
        loading = task
        var stored = await task.value
        guard !isLoaded else { return }
        isLoaded = true
        loading = nil

        let coupleId = keys.current.coupleId
        if let position = stored.position, position.coupleId != coupleId {
            hasLeftovers = true
            stored = Stored(failure: stored.failure)
        }
        var position = stored.position ?? SyncPosition(coupleId: coupleId, seq: lastSavedSeq ?? 0)
        if let lastSavedSeq { position.seq = min(position.seq, lastSavedSeq) }
        reader = LogReader(member: member, position: position)
        announcedStateRev = position.stateRev
        fetchedStateRev = position.stateRev
        known = KnownStates(stored: stored.states, rev: position.stateRev, member: member)
        outbox.merge(stored.outbox.filter { $0.isReadable(with: keys, by: member) })
        for state in stored.states.sorted(by: { $0.rev < $1.rev }) {
            // What the keys no longer open was reported when it arrived.
            let update = reader.update(for: state, with: keys)
            if case .unreadable = update { continue }
            listeners.send(update)
        }
        if let failure = stored.failure { listeners.send(.storageFailed(failure)) }
    }

    /// Reads the outbox again, because an extension that shares the store may have left something there.
    private func loadNewItems() async {
        guard isLoaded else { return await load() }
        mayHaveNewItems = false
        guard !isUnpaired, !hasLeftovers, let stored = try? await store.loadOutbox(), !isUnpaired else { return }
        outbox.merge(stored.filter { $0.isReadable(with: keys, by: member) })
        for lane in [Lane.sendEvents, .sendStates] { launch(lane) }
    }

    private static func read(_ store: any SyncStore) async -> Stored {
        do {
            return Stored(
                position: try await store.loadPosition(), outbox: try await store.loadOutbox(),
                states: try await store.loadStates())
        } catch {
            return Stored(failure: String(describing: error))
        }
    }

    private func savePosition() async {
        let position = reader.position
        await save { try await store.savePosition(position) }
    }

    /// Writes for the current pair. After the end of the pair there is nothing left to save.
    private func save(_ change: () async throws -> Void) async {
        guard !isUnpaired else { return }
        if hasLeftovers {
            hasLeftovers = false
            await write { try await store.removeAll() }
        }
        await write(change)
        // The pair was deleted while this was being written. Nothing may stay behind.
        if isUnpaired { await write { try await store.removeAll() } }
    }

    private func write(_ change: () async throws -> Void) async {
        do { try await change() } catch { listeners.send(.storageFailed(String(describing: error))) }
    }
}

extension EventBody {
    /// How long an unsent event keeps its meaning.
    var defaultValidity: Duration? {
        if case .live = self { return .milliseconds(LiveInvitation.lifetime) }
        return nil
    }
}
