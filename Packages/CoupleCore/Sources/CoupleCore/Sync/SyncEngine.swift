import Foundation

/// Keeps this device in step with the server: receives events and state values, and sends its own.
///
/// ```swift
/// let engine = SyncEngine(api: api, member: .a, keys: keys, store: FileSyncStore(folder: folder))
/// Task { for await update in await engine.updates() { model.handle(update) } }
/// await engine.start()
/// try await engine.send(.touch(TouchBody(pattern: pattern)))
/// ```
///
/// When the app goes to the background, call `flush()` within the time that the system still grants, and then
/// `stop()`. Without `flush()` a touch that is just being sent would wait for the next `start()`. A running engine
/// keeps itself alive.
///
/// Only one process may run the loop or call `catchUp(_:)` in `.commit` mode for a pair. An extension that shares
/// a `FileSyncStore` with the app may use `.peek`, `send(_:)` and `flush()`. What it could not send, the app sends
/// with its next `start()`, `wake()` or `catchUp(_:)`.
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

    private let api: CoupleAPI
    private let member: Member
    private let store: any SyncStore
    private let lastSavedSeq: Int64?
    private let clock: any CoupleClock
    private let random: any RandomSource
    private let settings: Settings

    private var keys: KeyRing
    private var reader: LogReader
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
    /// The time of the last state value that was sent, so that the server never takes a newer one for older.
    private var lastStateTime = Timestamp(0)
    /// When the server confirmed the deletion of a value, on the device clock.
    private var deletions: [Slot: Timestamp] = [:]
    /// The stored state values may still be sealed with an older key.
    private var mayNeedRenewal = true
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
        listeners.makeStream(startingWith: .status(status)) { [weak self] id in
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
        mayNeedRenewal = true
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
        await renewStoredStates()
        while !Task.isCancelled, missingEpoch == nil, fetchedStateRev != announcedStateRev {
            let target = announcedStateRev
            do throws(APIError) {
                let page = try await api.state(since: reader.position.stateRev)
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
        await renew(changes)
        return reading.updates
    }

    private func renewStoredStates() async {
        guard mayNeedRenewal, keys.hasOlderKeys else { return }
        mayNeedRenewal = false
        if let states = try? await store.loadStates() { await renew(states) }
    }

    /// After a new pairing the partner's new phone cannot open what was sealed before. Every device that knows both
    /// keys therefore seals the own values again. They keep their time, so nothing newer is ever overwritten.
    private func renew(_ states: [SealedState]) async {
        for state in states where state.epoch < keys.current.epoch {
            guard state.sender == member || state.slot == .shared,
                // A newer version is waiting already.
                !outbox.contains(id: OutboxItem.id(for: state.slot)),
                let old = state.box,
                let box = keys.reseal(
                    old, as: .state(state.slot), from: state.sender, epoch: state.epoch, by: member)
            else { continue }
            await enqueue(
                OutboxItem(
                    id: OutboxItem.id(for: state.slot), order: outbox.nextOrder(at: clock.now()),
                    epoch: keys.current.epoch,
                    content: .putState(slot: state.slot, writtenAt: .server(state.at), box: box)))
        }
    }

    // MARK: - Sending

    /// Queues an event and returns its id at once. A running engine sends it right away; otherwise it waits for
    /// `start()`, `flush()` or `catchUp(_:)`. The result comes later as `.sent` or `.notSent`.
    ///
    /// - Parameters:
    ///   - notify: How to announce it. Leave it out for the kind that belongs to the type of event.
    ///   - validity: Give up when it could not be sent within this time. Invitations to live sessions get two
    ///     minutes if nothing is given, everything else waits as long as it takes.
    @discardableResult
    public func send(
        _ body: EventBody, notify: NotifyKind? = nil, id: String = WireID.uuid(), validity: Duration? = nil
    ) async throws(CoupleCryptoError) -> String {
        guard let notify = notify ?? body.defaultNotify else { throw .unreadableContent }
        await load()
        let now = clock.now()
        let event = CoupleEvent(at: serverClock.serverTime(at: now), body: body)
        let box = try keys.current.seal(event, id: id, from: member)
        await enqueue(
            OutboxItem(
                id: id, order: outbox.nextOrder(at: now), epoch: keys.current.epoch,
                content: .event(notify: notify, box: box),
                expiresAt: (validity ?? body.defaultValidity).map { now + $0.wholeMilliseconds }))
        return id
    }

    /// Queues a new version of a state value. It replaces an older version that is still waiting.
    public func share(_ state: StateBody) async throws(CoupleCryptoError) {
        await load()
        let now = clock.now()
        let box = try keys.current.seal(state, from: member)
        await enqueue(
            OutboxItem(
                id: OutboxItem.id(for: state.slot), order: outbox.nextOrder(at: now), epoch: keys.current.epoch,
                content: .putState(slot: state.slot, writtenAt: .device(now), box: box)))
    }

    /// Queues the deletion of an own state value. It also replaces a version that is still waiting, and it is
    /// repeated until the server has confirmed it.
    public func stopSharing(_ slot: Slot) async {
        await load()
        await enqueue(
            OutboxItem(
                id: OutboxItem.id(for: slot), order: outbox.nextOrder(at: clock.now()), epoch: keys.current.epoch,
                content: .deleteState(slot: slot)))
    }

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

    private func runSending(_ lane: Lane) async {
        while !Task.isCancelled, missingEpoch == nil {
            if mayHaveNewItems {
                await loadNewItems()
                continue
            }
            guard let item = outbox.first(isEvent: lane == .sendEvents) else { break }
            if let error = await deliver(item) {
                guard !Task.isCancelled, await recover(from: error, in: lane) else { return }
            }
        }
        finish(lane)
    }

    private func sendOnce() async {
        for isEvent in [true, false] {
            while missingEpoch == nil, let item = outbox.first(isEvent: isEvent) {
                guard let error = await deliver(item) else { continue }
                await stopIfNecessary(error)
                break
            }
        }
    }

    /// Sends one item, or gives it up for good. Returns an error when it has to be tried again later.
    ///
    /// `flush()` and a running loop may send the same item twice. The server recognises it by its id.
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
                let answer = try await api.postEvent(
                    PostEventRequest(id: sealed.id, epoch: sealed.epoch, notify: notify, box: box))
                outcome = .sent(id: item.id, seq: answer.seq)
            case .putState(let slot, let writtenAt, let box):
                let at = try await serverTime(of: writtenAt, in: slot)
                _ = try await api.putState(slot, PutStateRequest(epoch: sealed.epoch, at: at, box: box))
            case .deleteState(let slot):
                try await delete(slot)
            }
            noteSuccess(in: item.isEvent ? .sendEvents : .sendStates)
            await complete(item, outcome)
            return nil
        } catch {
            guard error.advice == .never else { return error }
            return await reconsider(item, rejectedWith: error)
        }
    }

    /// The server keeps the value with the latest time. A device whose clock is ahead would therefore block all
    /// later values, so nothing is sent before the difference to the server is known.
    private func serverTime(
        of writtenAt: OutboxItem.StateTime, in slot: Slot
    ) async throws(APIError) -> Timestamp {
        let deviceTime: Timestamp
        switch writtenAt {
        case .server(let time): return time
        case .device(let time): deviceTime = time
        }
        if !serverClock.isKnown {
            let sent = clock.now()
            let info = try await api.couple()
            serverClock.record(sent: sent, received: clock.now(), serverTime: info.now)
        }
        var time = serverClock.serverTime(at: deviceTime)
        // The server also remembers when a value was deleted. What was shared again while the deletion was still on
        // its way must not look older than that.
        if let deletedAt = deletions[slot] { time = max(time, serverClock.latestServerTime(at: deletedAt)) }
        lastStateTime = max(time, lastStateTime + 1)
        return lastStateTime
    }

    private func delete(_ slot: Slot) async throws(APIError) {
        do throws(APIError) {
            try await api.deleteState(slot)
        } catch {
            // Nothing to delete is as good as deleted.
            guard case .notFound = error else { throw error }
        }
        deletions[slot] = clock.now()
    }

    /// After a new pairing the server refuses the old epoch. Such an item must wait for the new key instead of
    /// getting lost, so ask for the reason before giving up.
    private func reconsider(_ item: OutboxItem, rejectedWith rejection: APIError) async -> APIError? {
        do throws(APIError) {
            let epoch = try await api.couple().epoch
            guard epoch <= keys.current.epoch else {
                requireKey(epoch)
                return nil
            }
        } catch {
            if error.advice != .never { return error }
        }
        await complete(item, .notSent(id: item.id, reason: .rejected(rejection)))
        return nil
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
    /// In `.commit` mode the updates also go to the current listeners, and the outbox is sent. It is meant for
    /// background refresh inside the app. An extension must use `.peek`: it returns the same updates, but the app
    /// will still receive them itself later.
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
                let page = try await fetchEvents(after: position.seq, wait: 0, stateRev: nil)
                var states: StatePage?
                if page.stateRev != position.stateRev { states = try await api.state(since: position.stateRev) }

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
            await renewStoredStates()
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
        case .backoff, .never:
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
            setStatus(.stopped)
            hasLeftovers = false
            await write { try await store.removeAll() }
            listeners.send(.unpaired)
        case .never, .backoff, .after:
            break
        }
    }

    /// Rests until `update(keys:)` brings the key of this epoch.
    private func requireKey(_ epoch: Int) {
        missingEpoch = max(missingEpoch ?? 0, epoch)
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
    /// How long an unsent event keeps its meaning. The server forgets an unused live session after two minutes.
    var defaultValidity: Duration? {
        if case .live = self { return .seconds(120) }
        return nil
    }
}
