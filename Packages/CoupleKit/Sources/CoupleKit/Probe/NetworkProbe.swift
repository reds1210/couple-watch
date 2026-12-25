import Foundation
import Synchronization

/// Where the network measurements go. Set on the iPhone and copied to the watch.
public struct ProbeNetworkSettings: Codable, Equatable, Sendable {
    /// Only HTTPS works on a real watch.
    public var baseURL: String
    /// Answers at once.
    public var healthPath: String
    /// The server should hold this request for 25 seconds before it answers.
    public var pollPath: String
    /// The server should send pieces of the answer over time.
    public var streamPath: String

    public init(
        baseURL: String = "",
        healthPath: String = "/healthz",
        pollPath: String = "/healthz?wait=25",
        streamPath: String = "/healthz?wait=25&stream=1"
    ) {
        self.baseURL = baseURL
        self.healthPath = healthPath
        self.pollPath = pollPath
        self.streamPath = streamPath
    }

    public func url(for path: String) -> URL? {
        guard let base = URL(string: baseURL), base.scheme == "https", base.host() != nil else { return nil }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    // MARK: Storage

    private static let key = "probe.network"

    public static func load(from defaults: UserDefaults = .standard) -> ProbeNetworkSettings {
        guard let data = defaults.data(forKey: key) else { return ProbeNetworkSettings() }
        return (try? JSONDecoder().decode(ProbeNetworkSettings.self, from: data)) ?? ProbeNetworkSettings()
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

/// The result of one request.
public struct NetworkMeasurement: Equatable, Sendable {
    public var seconds: TimeInterval
    /// HTTP status, `nil` when no answer arrived.
    public var status: Int?
    public var failure: String?
    /// How the request travelled, for example `h2 reused cellular`.
    public var connection: String?

    public var isSuccess: Bool { status.map { 200..<300 ~= $0 } ?? false }

    public init(seconds: TimeInterval, status: Int? = nil, failure: String? = nil, connection: String? = nil) {
        self.seconds = seconds
        self.status = status
        self.failure = failure
        self.connection = connection
    }

    public var logText: String {
        var parts = ["seconds=\(seconds.probeSeconds)"]
        if let status { parts.append("status=\(status)") }
        if let failure { parts.append("error=\(failure)") }
        if let connection { parts.append("connection=[\(connection)]") }
        return parts.joined(separator: " ")
    }
}

/// Measures requests with `URLSession`, the only kind of networking a real watch allows.
public struct NetworkProbe: Sendable {
    public enum StreamEvent: Equatable, Sendable {
        case response(status: Int, seconds: TimeInterval)
        case chunk(bytes: Int, seconds: TimeInterval)
        case finished(failure: String?, seconds: TimeInterval)
    }

    private let session: URLSession

    public init() {
        session = URLSession(configuration: Self.configuration)
    }

    private static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        // Longer than the 25 seconds a long poll stays silent.
        configuration.timeoutIntervalForRequest = 40
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return configuration
    }

    public func get(_ url: URL) async -> NetworkMeasurement {
        let route = RouteRecorder()
        let start = ContinuousClock.Instant.now
        var result = NetworkMeasurement(seconds: 0)
        do {
            let (_, response) = try await session.data(from: url, delegate: route)
            result.status = (response as? HTTPURLResponse)?.statusCode
        } catch {
            result.failure = error.probeDescription
        }
        result.seconds = start.secondsUntilNow
        result.connection = route.description
        return result
    }

    /// Reports every piece of the body when it arrives.
    public func stream(_ url: URL) -> AsyncStream<StreamEvent> {
        AsyncStream { continuation in
            let recorder = ChunkRecorder(continuation: continuation)
            let session = URLSession(configuration: Self.configuration, delegate: recorder, delegateQueue: nil)
            let task = session.dataTask(with: url)
            continuation.onTermination = { _ in
                task.cancel()
                session.finishTasksAndInvalidate()
            }
            task.resume()
        }
    }
}

private final class RouteRecorder: NSObject, URLSessionTaskDelegate, Sendable {
    private let text = Mutex<String?>(nil)

    override var description: String { text.withLock { $0 } ?? "unknown" }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let transaction = metrics.transactionMetrics.last else { return }
        var parts = [
            transaction.networkProtocolName ?? "unknown",
            transaction.isReusedConnection ? "reused" : "new",
        ]
        if transaction.isCellular { parts.append("cellular") }
        if transaction.isProxyConnection { parts.append("proxy") }
        let route = parts.joined(separator: " ")
        text.withLock { $0 = route }
    }
}

private final class ChunkRecorder: NSObject, URLSessionDataDelegate, Sendable {
    private let continuation: AsyncStream<NetworkProbe.StreamEvent>.Continuation
    private let start = ContinuousClock.Instant.now

    init(continuation: AsyncStream<NetworkProbe.StreamEvent>.Continuation) {
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse
    ) async -> URLSession.ResponseDisposition {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        continuation.yield(.response(status: status, seconds: start.secondsUntilNow))
        return .allow
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        continuation.yield(.chunk(bytes: data.count, seconds: start.secondsUntilNow))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        continuation.yield(.finished(failure: error?.probeDescription, seconds: start.secondsUntilNow))
        continuation.finish()
    }
}

extension ContinuousClock.Instant {
    fileprivate var secondsUntilNow: TimeInterval { duration(to: .now) / .seconds(1) }
}
