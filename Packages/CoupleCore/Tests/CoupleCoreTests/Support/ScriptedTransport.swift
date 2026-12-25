import Foundation

@testable import CoupleCore

/// Answers requests from a list and remembers them. When the list is empty, a request waits until it is cancelled.
actor ScriptedTransport: HTTPTransport {
    struct Answer: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = "{}"
        /// How long the request takes on the test clock.
        var duration = Duration.zero
        /// Thrown instead of an answer.
        var error: (any Error)?

        static func ok(_ body: String, after duration: Duration = .zero) -> Answer {
            Answer(body: body, duration: duration)
        }

        static func failure(_ status: Int, code: String = "", headers: [String: String] = [:]) -> Answer {
            Answer(status: status, headers: headers, body: #"{"error":{"code":"\#(code)","message":"text"}}"#)
        }

        static func noConnection(after duration: Duration = .zero) -> Answer {
            Answer(duration: duration, error: ConnectionLost())
        }
    }

    private var answers: [Answer]
    private let clock: TestClock?
    private(set) var requests: [HTTPRequest] = []

    init(_ answers: [Answer] = [], clock: TestClock? = nil) {
        self.answers = answers
        self.clock = clock
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        guard !answers.isEmpty else {
            await waitUntilCancelled()
            throw CancellationError()
        }
        let answer = answers.removeFirst()
        clock?.advance(by: answer.duration)
        if let error = answer.error { throw error }
        return HTTPResponse(status: answer.status, headers: answer.headers, body: Data(answer.body.utf8))
    }
}

struct ConnectionLost: Error {}

extension HTTPRequest {
    /// Method, path and query, for example `GET /v1/couple`.
    var line: String {
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        return "\(method.rawValue) \(parts?.path ?? "")\(parts?.query.map { "?\($0)" } ?? "")"
    }

    var query: [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
    }

    var bodyText: String { String(decoding: body ?? Data(), as: UTF8.self) }
}
