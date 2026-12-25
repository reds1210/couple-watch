import Foundation

/// All endpoints of the server (section 5 of the protocol).
///
/// It sends one request per call and never repeats one by itself: see `APIError.advice`. `SyncEngine` and
/// `LiveChannel` do the repeating for events, state and live messages.
public struct CoupleAPI: Sendable {
    public let baseURL: URL
    /// nil before pairing. Only creating, claiming and recovering work without it.
    public let token: DeviceToken?
    private let transport: any HTTPTransport

    /// Seconds to wait for an ordinary answer, and on top of the `wait` of a long poll.
    private static let patience: TimeInterval = 15

    public init(baseURL: URL, transport: any HTTPTransport, token: DeviceToken? = nil) {
        self.baseURL = baseURL
        self.transport = transport
        self.token = token
    }

    /// The same server with another credential.
    public func with(token: DeviceToken) -> CoupleAPI {
        CoupleAPI(baseURL: baseURL, transport: transport, token: token)
    }

    // MARK: - Pairing and devices

    /// Creates a new pair with this phone as member `a`.
    public func createCouple(
        signupCode: String, recoverySecret: RecoverySecret, device: DeviceKind = .phone
    ) async throws(APIError) -> Registration {
        try await exchange(
            .post, ["couples"], needsToken: false,
            CreateCoupleRequest(
                signupCode: signupCode, recoveryHash: recoverySecret.hash, device: .init(kind: device)))
    }

    /// Opens an invitation. Pass a member to replace the lost phone of that person.
    public func createInvite(replacing member: Member? = nil) async throws(APIError) -> Invite {
        try await exchange(.post, ["invites"], CreateInviteRequest(replace: member))
    }

    /// Answers an invitation with the sealed key from `InviteLink.seal(_:)`.
    /// Until the other phone confirms, the new credential can only read the progress of the invitation.
    ///
    /// After a lost answer repeat the call with the same `sealed` and `recoverySecret`. Anything else looks like a
    /// second person who wants to use the invitation, and fails with `.conflict`.
    public func claimInvite(
        id: String, sealed: String, recoverySecret: RecoverySecret, device: DeviceKind = .phone
    ) async throws(APIError) -> Registration {
        try await exchange(
            .post, ["invites", "claim"], needsToken: false,
            ClaimInviteRequest(
                inviteId: id, sealed: sealed, recoveryHash: recoverySecret.hash, device: .init(kind: device)))
    }

    /// Where an invitation stands. Waits up to `wait` seconds for a change.
    public func inviteProgress(id: String, wait: Int = 20) async throws(APIError) -> InviteProgress {
        try await fetch(["invites", id], query: ["wait": String(wait)], wait: wait)
    }

    /// Completes the pairing after the answer could be opened. Returns the epoch of the new key.
    public func confirmInvite(id: String) async throws(APIError) -> InviteConfirmation {
        try await exchange(.post, ["invites", "confirm"], InviteReference(inviteId: id))
    }

    /// Makes an invitation useless, for example because its answer could not be opened.
    public func cancelInvite(id: String) async throws(APIError) {
        try await submit(.post, ["invites", "cancel"], InviteReference(inviteId: id))
    }

    /// Creates a credential for the own watch. An older watch credential of the same person stops working.
    public func addWatch() async throws(APIError) -> DeviceRegistration {
        try await exchange(.post, ["devices"], AddDeviceRequest(kind: .watch))
    }

    /// Moves a person to a new phone with the secret from the iCloud Keychain.
    public func recover(
        coupleId: String, member: Member, recoverySecret: RecoverySecret
    ) async throws(APIError) -> DeviceRegistration {
        try await exchange(
            .post, ["recover"], needsToken: false,
            RecoverRequest(
                coupleId: coupleId, member: member, recoverySecret: recoverySecret, device: .init(kind: .phone)))
    }

    /// Stores or deletes the push tokens of this device.
    public func updatePush(_ registration: PushRegistration) async throws(APIError) {
        try await submit(.put, ["devices", "me", "push"], registration)
    }

    /// The current epoch, and when the partner last had the app open on each device.
    public func couple() async throws(APIError) -> CoupleInfo {
        try await fetch(["couple"])
    }

    /// Ends the pairing for both people and deletes everything on the server at once.
    public func deleteCouple() async throws(APIError) {
        _ = try await perform(.delete, ["couple"])
    }

    // MARK: - Events

    /// Returns the position in the log. Sending the same `id` again returns the same position.
    public func postEvent(_ event: PostEventRequest) async throws(APIError) -> PostEventResponse {
        try await exchange(.post, ["events"], event)
    }

    /// The log after a position. The server takes `after` as proof that this device has everything up to there, and
    /// the request itself as a sign that the app is open. So this is only for an app on the screen: everything in the
    /// background uses `peekEvents(after:limit:)`.
    ///
    /// - Parameters:
    ///   - wait: Seconds to wait for something new, at most 25. 0 answers at once.
    ///   - stateRev: The known state revision. A different one on the server ends the waiting.
    public func events(
        after seq: Int64, wait: Int = 0, limit: Int = 50, stateRev: Int64? = nil
    ) async throws(APIError) -> EventsPage {
        var query = ["after": String(seq), "wait": String(wait), "limit": String(limit)]
        query["stateRev"] = stateRev.map { String($0) }
        return try await fetch(["events"], query: query, wait: wait)
    }

    /// The log after a position, without confirming anything. It creates no receipts, never waits, does not count as an
    /// open app, and a long poll goes on undisturbed.
    public func peekEvents(after seq: Int64, limit: Int = 50) async throws(APIError) -> EventsPage {
        try await fetch(["events"], query: ["after": String(seq), "limit": String(limit), "peek": "1"])
    }

    /// The event at one position of the log, for a notification that came without its content (`PushEvent.box`).
    /// Open it with `CoupleKeys.open(_:)`. nil when the server does not have it any more. It confirms nothing.
    public func event(seq: Int64) async throws(APIError) -> SealedEvent? {
        let page = try await peekEvents(after: seq - 1, limit: 1)
        // When this entry is gone, the answer contains the one after it.
        guard case .event(let event)? = page.items.first, event.seq == seq else { return nil }
        return event
    }

    /// Reports events that arrived through a push notification.
    public func postReceipts(ids: [String]) async throws(APIError) {
        try await submit(.post, ["receipts"], PostReceiptsRequest(ids: ids))
    }

    // MARK: - State

    /// Stores an own value or the common one. The server ignores it when it has a later one.
    public func putState(_ slot: Slot, _ value: PutStateRequest) async throws(APIError) -> PutStateResponse {
        try await exchange(.put, ["state", slot.rawValue], value)
    }

    /// The state values of both people that changed after a revision. 0 returns all of them.
    public func state(since rev: Int64 = 0) async throws(APIError) -> StatePage {
        try await fetch(["state"], query: ["since": String(rev)])
    }

    /// Deletes an own value. The partner loses it at once.
    ///
    /// - Parameter time: The server ignores the deletion when it has a later value.
    public func deleteState(_ slot: Slot, at time: Timestamp) async throws(APIError) {
        _ = try await perform(.delete, ["state", slot.rawValue], query: ["at": String(time.milliseconds)])
    }

    // MARK: - Files

    /// Uploads a file that was encrypted with `CoupleKeys.sealBlob(_:id:from:)`.
    public func putBlob(id: String, _ sealed: Data) async throws(APIError) {
        guard sealed.count <= WireLimits.maximumBlobSize else { throw .tooLarge }
        _ = try await perform(
            .put, ["blobs", id], body: sealed, contentType: "application/octet-stream", timeout: 60)
    }

    /// Downloads a file. Decrypt it with `CoupleKeys.openBlob(_:id:from:)`.
    public func blob(id: String) async throws(APIError) -> Data {
        try await perform(.get, ["blobs", id], timeout: 60).body
    }

    // MARK: - Live sessions

    /// Passes a message on to the partner. The server keeps it only in memory.
    public func postLive(session: String, _ message: PostLiveRequest) async throws(APIError) {
        try await submit(.post, ["live", session], message)
    }

    /// The partner's messages after a cursor. Waits up to `wait` seconds for something new.
    public func live(session: String, after cursor: Int64, wait: Int = 20) async throws(APIError) -> LivePage {
        try await fetch(["live", session], query: ["after": String(cursor), "wait": String(wait)], wait: wait)
    }

    // MARK: - Location

    /// Asks the partner's phone for a fresh location. The answer never tells whether they share it.
    public func requestLocation() async throws(APIError) {
        _ = try await perform(.post, ["location", "request"])
    }

    // MARK: - Requests

    private func fetch<Answer: Decodable>(
        _ path: [String], query: [String: String] = [:], wait: Int = 0
    ) async throws(APIError) -> Answer {
        let response = try await perform(.get, path, query: query, timeout: Self.patience + Double(max(0, wait)))
        return try decode(response)
    }

    private func exchange<Answer: Decodable>(
        _ method: HTTPRequest.Method, _ path: [String], needsToken: Bool = true, _ content: some Encodable
    ) async throws(APIError) -> Answer {
        try decode(try await perform(method, path, needsToken: needsToken, body: encode(content)))
    }

    private func submit(
        _ method: HTTPRequest.Method, _ path: [String], _ content: some Encodable
    ) async throws(APIError) {
        _ = try await perform(method, path, body: encode(content))
    }

    private func perform(
        _ method: HTTPRequest.Method, _ path: [String], query: [String: String] = [:], needsToken: Bool = true,
        body: Data? = nil, contentType: String = "application/json", timeout: TimeInterval = CoupleAPI.patience
    ) async throws(APIError) -> HTTPResponse {
        var headers = ["Accept": "application/json"]
        if needsToken {
            guard let token else { throw .unauthorized }
            headers["Authorization"] = token.authorizationHeader
        }
        if body != nil { headers["Content-Type"] = contentType }
        let request = HTTPRequest(
            method: method, url: try url(path, query), headers: headers, body: body, timeout: timeout)
        let response: HTTPResponse
        do {
            response = try await transport.send(request)
        } catch {
            if Task.isCancelled { throw .cancelled }
            throw .network(Self.name(of: error))
        }
        guard (200...299).contains(response.status) else { throw APIError(response) }
        return response
    }

    /// Identifiers become path segments, so everything except the unreserved characters is escaped.
    private func url(_ path: [String], _ query: [String: String]) throws(APIError) -> URL {
        var text = baseURL.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        text += "/v1"
        for segment in path {
            let escaped = segment.escapedForURL
            guard !escaped.isEmpty, escaped != ".", escaped != ".." else { throw .badRequest("Invalid identifier") }
            text += "/\(escaped)"
        }
        if !query.isEmpty {
            text += "?" + query.sorted { $0.key < $1.key }
                .map { "\($0.key.escapedForURL)=\($0.value.escapedForURL)" }.joined(separator: "&")
        }
        guard let url = URL(string: text) else { throw .badRequest("Invalid server address") }
        return url
    }

    /// Domain and code are enough for a log. The full text of a `URLError` would include the address.
    private static func name(of error: any Error) -> String {
        guard let known = error as? any CustomNSError else { return String(describing: type(of: error)) }
        return "\(type(of: known).errorDomain) \(known.errorCode)"
    }

    private func encode(_ content: some Encodable) throws(APIError) -> Data {
        do { return try WireJSON.encode(content) } catch { throw .badRequest("The request cannot be written") }
    }

    private func decode<Answer: Decodable>(_ response: HTTPResponse) throws(APIError) -> Answer {
        do { return try WireJSON.decode(Answer.self, from: response.body) } catch { throw .unreadableResponse }
    }
}

extension String {
    /// Percent-encoded UTF-8. Only the characters that mean nothing in a URL stay as they are.
    var escapedForURL: String {
        var result = ""
        for byte in utf8 {
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "."),
                UInt8(ascii: "_"), UInt8(ascii: "~"):
                result.unicodeScalars.append(Unicode.Scalar(byte))
            default:
                result += "%" + Hex.encode([byte]).uppercased()
            }
        }
        return result
    }
}
