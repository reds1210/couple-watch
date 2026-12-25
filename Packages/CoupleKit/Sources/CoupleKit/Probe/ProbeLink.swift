#if os(iOS) || os(watchOS)
import Observation
import WatchConnectivity

/// Connects the probe screens of the two apps. The watch sends its log and its push tokens, the iPhone sends the
/// network settings.
@MainActor
@Observable
public final class ProbeLink {
    public enum LogTransfer: Equatable, Sendable {
        case idle, sending, sent
        case failed(String)
    }

    /// Push tokens of the watch, on the iPhone.
    public private(set) var watchTokens: [PushTokenKind: String] = [:]
    /// Settings from the iPhone, on the watch.
    public private(set) var networkSettings: ProbeNetworkSettings
    /// Changes whenever a new watch log has arrived on the iPhone.
    public private(set) var watchLogDate: Date?
    /// State of the last log transfer, on the watch.
    public private(set) var logTransfer = LogTransfer.idle

    /// Copy of the watch log on the iPhone.
    public nonisolated static var watchLogURL: URL {
        ProbeLog.sharedDirectory.appending(path: "couple-probe-watch.txt")
    }

    private static let watchLogDateKey = "probe.watchLogDate"

    private var delegate: LinkDelegate?
    private var listener: Task<Void, Never>?

    /// Pass sample data for demo mode, where `activate()` is never called.
    public init(
        networkSettings: ProbeNetworkSettings = .load(),
        watchTokens: [PushTokenKind: String] = [:],
        watchLogDate: Date? = nil
    ) {
        self.networkSettings = networkSettings
        self.watchTokens = watchTokens
        self.watchLogDate = watchLogDate
    }

    public func activate() {
        guard delegate == nil, WCSession.isSupported() else { return }
        let (events, continuation) = AsyncStream.makeStream(of: LinkEvent.self)
        let delegate = LinkDelegate(continuation: continuation)
        self.delegate = delegate
        listener = Task { [weak self] in
            for await event in events {
                self?.handle(event)
            }
        }
        watchLogDate = UserDefaults.standard.object(forKey: Self.watchLogDateKey) as? Date
        WCSession.default.delegate = delegate
        WCSession.default.activate()
    }

    private func handle(_ event: LinkEvent) {
        switch event {
        case .activated:
            publish()
        case .tokens(let tokens):
            watchTokens = tokens
        case .settings(let settings):
            networkSettings = settings
            settings.save()
        case .logReceived(let date):
            watchLogDate = date
            UserDefaults.standard.set(date, forKey: Self.watchLogDateKey)
        case .logDelivered(let failure):
            logTransfer = failure.map(LogTransfer.failed) ?? .sent
        }
    }

    // MARK: Sending

    /// Sends what the other app should know. Only the newest state counts, so it is safe to call this often.
    public func publish() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        #if os(iOS)
        let context = LinkContext.encode(networkSettings)
        #else
        let context = LinkContext.encode(PushTokenStore.all())
        #endif
        do {
            try WCSession.default.updateApplicationContext(context)
        } catch {
            ProbeLog.shared.write(.app, "link context failed \(error.probeDescription)")
        }
    }

    #if os(iOS)
    public func update(networkSettings: ProbeNetworkSettings) {
        self.networkSettings = networkSettings
        networkSettings.save()
        publish()
    }
    #endif

    #if os(watchOS)
    /// Transfers a copy of the log, because the original keeps growing.
    public func sendLog() {
        guard WCSession.default.activationState == .activated else {
            logTransfer = .failed("not activated")
            return
        }
        let copy = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
        do {
            try FileManager.default.copyItem(at: ProbeLog.shared.fileURL, to: copy)
        } catch {
            logTransfer = .failed(error.probeDescription)
            return
        }
        logTransfer = .sending
        WCSession.default.transferFile(copy, metadata: nil)
    }
    #endif
}

private enum LinkEvent: Sendable {
    case activated
    case tokens([PushTokenKind: String])
    case settings(ProbeNetworkSettings)
    case logReceived(Date)
    case logDelivered(failure: String?)
}

/// The application context in both directions, reduced to property list types.
private enum LinkContext {
    private static let tokensKey = "pushTokens"
    private static let networkKey = "probeNetwork"

    static func encode(_ tokens: [PushTokenKind: String]) -> [String: Any] {
        [tokensKey: Dictionary(uniqueKeysWithValues: tokens.map { ($0.key.rawValue, $0.value) })]
    }

    static func encode(_ settings: ProbeNetworkSettings) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(settings) else { return [:] }
        return [networkKey: data]
    }

    static func decode(_ context: [String: Any]) -> [LinkEvent] {
        var events: [LinkEvent] = []
        if let stored = context[tokensKey] as? [String: String] {
            var tokens: [PushTokenKind: String] = [:]
            for (name, token) in stored {
                if let kind = PushTokenKind(rawValue: name) { tokens[kind] = token }
            }
            events.append(.tokens(tokens))
        }
        if let data = context[networkKey] as? Data,
           let settings = try? JSONDecoder().decode(ProbeNetworkSettings.self, from: data) {
            events.append(.settings(settings))
        }
        return events
    }
}

/// WatchConnectivity calls its delegate on a background thread.
private final class LinkDelegate: NSObject, WCSessionDelegate, Sendable {
    private let continuation: AsyncStream<LinkEvent>.Continuation

    init(continuation: AsyncStream<LinkEvent>.Continuation) {
        self.continuation = continuation
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        guard activationState == .activated else { return }
        receive(session.receivedApplicationContext)
        continuation.yield(.activated)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    private func receive(_ context: [String: Any]) {
        for event in LinkContext.decode(context) {
            continuation.yield(event)
        }
    }

    func session(
        _ session: WCSession,
        didFinish fileTransfer: WCSessionFileTransfer,
        error: (any Error)?
    ) {
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
        continuation.yield(.logDelivered(failure: error?.probeDescription))
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Another watch took over: activate the session again for the new one.
    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    /// The system deletes the received file as soon as this method returns.
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let target = ProbeLink.watchLogURL
        do {
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: file.fileURL, to: target)
            continuation.yield(.logReceived(.now))
        } catch {
            ProbeLog.shared.write(.app, "link log failed \(error.probeDescription)")
        }
    }
    #endif
}
#endif
