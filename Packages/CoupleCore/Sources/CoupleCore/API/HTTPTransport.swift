import Foundation

/// The one thing the package needs from the platform: sending an HTTPS request.
///
/// The apps implement it with `URLSession`. Rules for implementations:
/// - Return every response, whatever its status. Throw only when there is no response.
/// - Honour `HTTPRequest.timeout`. Long polls stay silent for up to 25 seconds.
/// - Stop the request when the surrounding task is cancelled, and throw.
/// - Do not follow redirects, retry or cache: `CoupleAPI` and `SyncEngine` decide about that.
public protocol HTTPTransport: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

/// One HTTPS request, ready to be sent.
public struct HTTPRequest: Sendable, Hashable {
    public enum Method: String, Sendable, Hashable {
        case get = "GET"
        case post = "POST"
        case put = "PUT"
        case delete = "DELETE"
    }

    public var method: Method
    public var url: URL
    /// Includes the credential of the device, so do not log it.
    public var headers: [String: String]
    public var body: Data?
    /// Seconds without an answer after which to give up. Long polls already include their waiting time.
    public var timeout: TimeInterval

    public init(
        method: Method, url: URL, headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = 15
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.timeout = timeout
    }
}

/// The answer to an `HTTPRequest`, whatever its status.
public struct HTTPResponse: Sendable, Hashable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    /// Header names are not case sensitive.
    public func header(_ name: String) -> String? {
        headers.first { $0.key.lowercased() == name.lowercased() }?.value
    }
}
