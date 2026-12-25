import Foundation

/// Why a call to the server failed (table in section 5 of the protocol).
///
/// The texts are for logs only and never for the user interface.
public enum APIError: Error, Sendable, Hashable {
    /// 400
    case badRequest(String)
    /// 401: this device has no valid credential any more.
    case unauthorized
    /// 403
    case forbidden(String)
    /// 404
    case notFound(String)
    /// 409: the invitation was used already, or there are two people already.
    case conflict(String)
    /// 409 with the code `stale_epoch`: the content was encrypted with a key from before a new pairing.
    case staleEpoch
    /// 409 with the code `stale_settings`: the value was made with old sharing settings, or there are none yet.
    case staleSettings
    /// 410 with the code `unpaired`: the pair was deleted.
    case unpaired
    /// 413
    case tooLarge
    /// 429, with the seconds from `Retry-After` when the server sent them.
    case rateLimited(retryAfter: Double?)
    /// 5xx
    case server(status: Int)
    /// Any other status, or one from the 400s without an error code: that answer came from a proxy or a wrong
    /// address and not from our server.
    case unexpected(status: Int)
    /// A success whose content could not be read.
    case unreadableResponse
    /// No response at all: offline, timed out, or the connection broke.
    case network(String)
    /// The surrounding task was cancelled.
    case cancelled

    /// What the caller should do next.
    public var advice: RetryAdvice {
        switch self {
        case .badRequest, .forbidden, .notFound, .conflict, .tooLarge: return .never
        case .staleEpoch: return .renewKey
        case .staleSettings: return .renewSettings
        case .unauthorized: return .pairAgain
        case .unpaired: return .wipe
        case .rateLimited(let seconds): return seconds.map { .after(seconds: $0) } ?? .backoff
        case .server, .unexpected, .unreadableResponse, .network, .cancelled: return .backoff
        }
    }
}

/// How to continue after an `APIError`.
public enum RetryAdvice: Sendable, Hashable {
    /// The same request would fail again.
    case never
    /// Repeat it with growing pauses.
    case backoff
    /// Repeat it, but not before this many seconds have passed.
    case after(seconds: Double)
    /// Wait for the new key, encrypt the content again and repeat it.
    case renewKey
    /// Fetch the sharing settings, make the value again and repeat it.
    case renewSettings
    /// Stop polling and ask the user to pair again.
    case pairAgain
    /// Stop, delete everything on this device and go back to the pairing screen.
    case wipe
}

extension APIError {
    /// Reads a response whose status is not a success.
    init(_ response: HTTPResponse) {
        struct Envelope: Decodable {
            struct Content: Decodable {
                var code: String?
                var message: String?
            }
            var error: Content
        }
        let content = (try? WireJSON.decode(Envelope.self, from: response.body))?.error
        let code = content?.code ?? ""
        let text = [code, content?.message ?? ""].filter { !$0.isEmpty }.joined(separator: ": ")
        switch response.status {
        case 429: self = .rateLimited(retryAfter: Self.seconds(response.header("Retry-After")))
        case 500...599: self = .server(status: response.status)
        // Only our own server decides for good. Because of these errors the app stops, deletes its data or gives up
        // what was waiting to be sent.
        case _ where code.isEmpty: self = .unexpected(status: response.status)
        case 400: self = .badRequest(text)
        case 401: self = .unauthorized
        case 403: self = .forbidden(text)
        case 404: self = .notFound(text)
        case 409 where code == "stale_epoch": self = .staleEpoch
        case 409 where code == "stale_settings": self = .staleSettings
        case 409: self = .conflict(text)
        case 410 where code == "unpaired": self = .unpaired
        case 413: self = .tooLarge
        default: self = .unexpected(status: response.status)
        }
    }

    private static func seconds(_ text: String?) -> Double? {
        guard let text, let seconds = Double(text.trimmingCharacters(in: .whitespaces)), seconds.isFinite,
            seconds >= 0
        else { return nil }
        return min(seconds, 24 * 60 * 60)
    }
}
