import Foundation

/// Something that happened in a live session.
public enum LiveUpdate: Sendable, Hashable {
    case message(ReceivedLiveMessage)
    /// Only for the person who invited: how the partner reacted.
    case invitation(InvitationState)
    /// The same meaning as in `SyncEngine`. `stopped`, `needsPairing` and `needsKey` end the session.
    case status(ConnectionStatus)
}

/// A decrypted live message from the partner.
public struct ReceivedLiveMessage: Sendable, Hashable {
    public let message: LiveMessage
    /// The number the sender gave to it.
    public let n: Int64
    /// When the server received it.
    public let serverTime: Timestamp
    /// The same moment on the clock of this device: the input for `HeartFeed.receive(bpm:at:)`.
    /// A message can be up to two minutes old, because the server hands out the latest ones to whoever joins.
    public let deviceTime: Timestamp
}

/// Sends and receives in one live session. Nothing is stored, and old values are worthless, so it differs from
/// `SyncEngine`: a waiting heart rate is replaced by a newer one, and what could not be sent in time is dropped.
///
/// ```swift
/// let invitation = LiveInvitation(kind: .heart)
/// try await engine.send(.live(invitation))
/// let channel = LiveChannel(session: invitation.session, api: api, member: .a, keys: keys, isInviter: true)
/// Task { for await update in await channel.updates() { model.handle(update) } }
/// await channel.start()
/// await channel.send(.heartRate(bpm: 72, at: Timestamp(Date())))
/// await channel.stop()
/// ```
///
/// The partner opens the same session and answers with `.join(at:)` or `.later(at:)`. In each session only one device
/// of a person may send.
public actor LiveChannel {
    /// Numbers that rarely need a change.
    public struct Settings: Sendable, Hashable {
        /// Long polls of 20 seconds, and short ones of 3 seconds where long ones do not work.
        public var polling = PollPolicy(longWait: 20)
        /// Pauses after failed requests. They are short, because someone is looking at the screen.
        public var backoff = Backoff(first: 0.5, maximum: 8)
        /// The server accepts five messages per second.
        public var shortestSendInterval = Duration.milliseconds(200)
        /// A message that could not be sent for this long is dropped. The answer to an invitation keeps its meaning
        /// for as long as the invitation is valid.
        public var lifetime = Duration.seconds(15)

        public init() {}
    }

    private struct Outgoing {
        let message: LiveMessage
        let queuedAt: Duration
        /// Set before the first attempt. A repetition is exactly the same, so the server can recognise it.
        var request: PostLiveRequest?
    }

    public nonisolated let session: String

    private let api: CoupleAPI
    private let member: Member
    private let keys: CoupleKeys
    private let clock: any CoupleClock
    private let random: any RandomSource
    private let settings: Settings

    private var isRunning = false
    private var receiver: Task<Void, Never>?
    private var sender: Task<Void, Never>?
    /// Waits for the end of the invitation.
    private var expiry: Task<Void, Never>?
    private var polling: PollPolicy
    private var cursor: Int64 = 0
    private var received = ReceivedNumbers()
    private var lastSent: Int64 = 0
    private var lastSendTime: Duration?
    private var queue: [Outgoing] = []
    private var listeners = Broadcaster<LiveUpdate>()

    public private(set) var status = ConnectionStatus.stopped

    /// How the partner reacted to the invitation. nil for the person who was invited. Changes are also part of
    /// `updates()`.
    public private(set) var invitation: InvitationState?

    /// The estimated difference between the clocks of the server and this device, for `BreathPlan`.
    public private(set) var serverClock: ServerClock

    /// - Parameters:
    ///   - session: The identifier from `LiveInvitation`.
    ///   - isInviter: True for the person who sent the invitation. The two minutes for an answer begin now, so
    ///     create the channel right after sending it.
    ///   - serverClock: Pass the one of `SyncEngine`, which is usually exact already.
    public init(
        session: String, api: CoupleAPI, member: Member, keys: CoupleKeys, isInviter: Bool = false,
        serverClock: ServerClock = ServerClock(), clock: any CoupleClock = SystemCoupleClock(),
        random: any RandomSource = SystemRandomSource(), settings: Settings = Settings()
    ) {
        self.session = session
        self.api = api
        self.member = member
        self.keys = keys
        self.serverClock = serverClock
        self.clock = clock
        self.random = random
        self.settings = settings
        polling = settings.polling
        if isInviter { invitation = .waiting(until: clock.now() + LiveInvitation.lifetime) }
    }

    deinit {
        listeners.finish()
    }

    /// A new stream of updates. It begins with the current status, and with the state of the invitation for the person
    /// who sent it. Subscribe before `start()`.
    public func updates() -> AsyncStream<LiveUpdate> {
        var first = [LiveUpdate.status(status)]
        if let invitation { first.append(.invitation(invitation)) }
        return listeners.makeStream(startingWith: first) { [weak self] id in
            Task { [weak self] in await self?.removeListener(id) }
        }
    }

    private func removeListener(_ id: Int) {
        listeners.remove(id)
    }

    private func setStatus(_ new: ConnectionStatus) {
        guard new != status else { return }
        status = new
        listeners.send(.status(new), isKept: false)
    }

    private func setInvitation(_ new: InvitationState?) {
        guard let new, new != invitation else { return }
        invitation = new
        listeners.send(.invitation(new), isKept: false)
    }

    /// Lets an invitation that nobody answers end in time.
    private func watchInvitation() {
        guard case .waiting(let end) = invitation else { return }
        expiry = Task { await self.expireInvitation(at: end) }
    }

    private func expireInvitation(at end: Timestamp) async {
        try? await clock.sleep(for: .milliseconds(max(0, end - clock.now())))
        guard !Task.isCancelled, case .waiting = invitation else { return }
        setInvitation(.expired)
    }

    // MARK: - Running

    /// Starts receiving, and sends what was queued before.
    public func start() {
        guard !isRunning else { return }
        isRunning = true
        polling = settings.polling
        receiver = Task { await self.receive() }
        startSender()
        watchInvitation()
    }

    /// Ends the session on this device.
    ///
    /// - Parameter sayingBye: Tells the partner, with a single attempt. Without it, or when it fails, the partner
    ///   notices after 15 seconds that no heart rate arrives any more. Pass false for a short interruption: a waiting
    ///   invitation then goes on with the next `start()`.
    public func stop(sayingBye: Bool = true) async {
        let wasRunning = isRunning
        if sayingBye { setInvitation(invitation?.after(.bye)) }
        end(.stopped)
        guard sayingBye, wasRunning, let request = seal(.bye) else { return }
        try? await api.postLive(session: session, request)
    }

    private func end(_ status: ConnectionStatus) {
        isRunning = false
        for task in [receiver, sender, expiry] { task?.cancel() }
        receiver = nil
        sender = nil
        expiry = nil
        queue = []
        setStatus(status)
    }

    // MARK: - Receiving

    private func receive() async {
        guard !Task.isCancelled else { return }
        setStatus(.connecting)
        var backoff = settings.backoff
        var idleBackoff = Backoff(first: 1, maximum: 10)
        while !Task.isCancelled {
            let wait = polling.nextWait
            let began = clock.uptime()
            let sent = clock.now()
            do throws(APIError) {
                let page = try await api.live(session: session, after: cursor, wait: wait)
                guard !Task.isCancelled else { return }
                let elapsed = clock.uptime() - began
                serverClock.record(sent: sent, received: clock.now(), serverTime: page.now)
                polling.succeeded(wait: wait, elapsed: elapsed)
                backoff.reset()
                setStatus(.online(polling.mode))
                if handle(page) || wait == 0 || elapsed >= .seconds(wait) / 2 {
                    idleBackoff.reset()
                } else {
                    // See `SyncEngine`: an early answer without news must not lead to a race.
                    try? await clock.sleep(for: idleBackoff.next(using: random))
                }
            } catch {
                guard !Task.isCancelled else { return }
                polling.failed(wait: wait)
                guard let pause = length(ofPauseAfter: error, &backoff) else { return }
                setStatus(.offline(nextAttempt: clock.now() + pause.wholeMilliseconds))
                try? await clock.sleep(for: pause)
            }
        }
    }

    /// Returns false when the page had nothing new.
    private func handle(_ page: LivePage) -> Bool {
        // The server keeps a session only in memory. A smaller cursor means that it had to begin again.
        let isNewSession = page.cursor < cursor
        cursor = page.cursor
        var hasNews = isNewSession
        let now = clock.now()
        for item in page.items.sorted(by: { $0.cursor < $1.cursor }) {
            guard item.sender == member.partner, received.isNew(item.n) else { continue }
            // The number counts only once it is proven to be genuine. Otherwise a forged item could block all
            // later ones.
            guard let message = try? keys.open(item, session: session) else { continue }
            received.insert(item.n)
            hasNews = true
            setInvitation(invitation?.after(message))
            listeners.send(
                .message(
                    ReceivedLiveMessage(
                        message: message, n: item.n, serverTime: item.at,
                        deviceTime: now - max(0, page.now - item.at))))
        }
        return hasNews
    }

    // MARK: - Sending

    /// Queues a message for the partner. It is sent as soon as the channel runs and the server allows it.
    public func send(_ message: LiveMessage) {
        // Only the newest measurement is worth sending. What is on its way already stays.
        queue.removeAll { $0.request == nil && $0.message.isOutdated(by: message) }
        queue.append(Outgoing(message: message, queuedAt: clock.uptime(), request: nil))
        startSender()
    }

    private func startSender() {
        guard isRunning, sender == nil, !queue.isEmpty else { return }
        sender = Task { await self.sendQueue() }
    }

    private func sendQueue() async {
        var backoff = settings.backoff
        while !Task.isCancelled {
            queue.removeAll { clock.uptime() - $0.queuedAt >= max(settings.lifetime, $0.message.lifetime) }
            guard let next = queue.first else {
                // No `await` since the check, so a new message cannot be overlooked.
                sender = nil
                return
            }
            if let lastSendTime {
                let pause = lastSendTime + settings.shortestSendInterval - clock.uptime()
                if pause > .zero {
                    try? await clock.sleep(for: pause)
                    continue
                }
            }
            guard let request = next.request ?? seal(next.message) else {
                queue.removeFirst()
                continue
            }
            queue[0].request = request
            lastSendTime = clock.uptime()
            do throws(APIError) {
                try await api.postLive(session: session, request)
                backoff.reset()
                queue.removeAll { $0.request?.n == request.n }
            } catch {
                guard !Task.isCancelled else { return }
                if error.advice == .never {
                    queue.removeAll { $0.request?.n == request.n }
                } else {
                    guard let pause = length(ofPauseAfter: error, &backoff) else { return }
                    try? await clock.sleep(for: pause)
                }
            }
        }
    }

    /// Encrypts a message under the next number.
    ///
    /// The numbers follow the clock, so they keep rising when the app starts again in the same session.
    /// `ReceivedNumbers` relies on that.
    private func seal(_ message: LiveMessage) -> PostLiveRequest? {
        let n = max(lastSent + 1, clock.now().milliseconds)
        guard let box = try? keys.seal(message, session: session, n: n, from: member) else { return nil }
        lastSent = n
        return PostLiveRequest(n: n, epoch: keys.epoch, box: box)
    }

    /// How long to wait after an error. Returns nil, and ends the session, when repeating makes no sense.
    private func length(ofPauseAfter error: APIError, _ backoff: inout Backoff) -> Duration? {
        let usual = backoff.next(using: random)
        switch error.advice {
        case .pairAgain:
            end(.needsPairing)
            return nil
        case .wipe:
            end(.stopped)
            return nil
        case .renewKey:
            // A channel has one key. The app makes a new channel as soon as it has the new one.
            end(.needsKey(epoch: keys.epoch + 1))
            return nil
        case .after(let seconds):
            return .milliseconds(Milliseconds(seconds * 1000))
        case .never, .backoff, .renewSettings:
            return usual
        }
    }
}

/// Tells new messages from old and repeated ones.
///
/// The numbers of a sender rise with their clock. A clock that was corrected while the app started again may lie
/// slightly behind, so a number may be somewhat lower than the highest one. But no number is accepted twice.
struct ReceivedNumbers: Sendable {
    /// A number that is this much lower than the highest one is too old.
    static let tolerance: Int64 = 5_000

    private var highest: Int64 = 0
    private var latest: Set<Int64> = []

    func isNew(_ n: Int64) -> Bool {
        n >= 0 && n > highest - Self.tolerance && !latest.contains(n)
    }

    mutating func insert(_ n: Int64) {
        highest = max(highest, n)
        latest.insert(n)
        latest = latest.filter { $0 > highest - Self.tolerance }
    }
}

extension LiveMessage {
    /// True for a measurement that `newer` replaces.
    fileprivate func isOutdated(by newer: LiveMessage) -> Bool {
        switch (self, newer) {
        case (.heartRate, .heartRate), (.move, .move): return true
        default: return false
        }
    }

    /// How long the message is worth sending, if that is longer than usual.
    fileprivate var lifetime: Duration {
        switch self {
        case .join, .later: return .milliseconds(LiveInvitation.lifetime)
        default: return .zero
        }
    }
}
