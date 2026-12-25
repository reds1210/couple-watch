import Foundation
import Testing

@testable import CoupleCore

@Suite(.timeLimit(.minutes(1))) struct CoupleAPITests {
    private let server = URL(string: "https://example.invalid/")!

    private func api(_ transport: ScriptedTransport, token: DeviceToken? = Fixture.token(.a)) -> CoupleAPI {
        CoupleAPI(baseURL: server, transport: transport, token: token)
    }

    /// Runs one call and returns the request it sent.
    private func request<Answer: Sendable>(
        answer: ScriptedTransport.Answer = .ok("{}"), token: DeviceToken? = Fixture.token(.a),
        _ call: (CoupleAPI) async throws -> Answer
    ) async throws -> (request: HTTPRequest, answer: Answer) {
        let transport = ScriptedTransport([answer])
        let answer = try await call(api(transport, token: token))
        let requests = await transport.requests
        #expect(requests.count == 1)
        return (try #require(requests.first), answer)
    }

    // MARK: Endpoints

    @Test func createCouple() async throws {
        let secret = RecoverySecret()
        let body = """
            {"coupleId":"\(Fixture.coupleId)","member":"a","deviceId":"d","token":"\(Fixture.token(.a).text)","epoch":1}
            """
        let (request, answer) = try await request(answer: .ok(body), token: nil) {
            try await $0.createCouple(signupCode: "code", recoverySecret: secret)
        }
        #expect(request.line == "POST /v1/couples")
        #expect(request.url.absoluteString == "https://example.invalid/v1/couples")
        #expect(request.headers["Authorization"] == nil)
        #expect(request.headers["Content-Type"] == "application/json")
        #expect(
            request.bodyText
                == #"{"device":{"kind":"phone"},"recoveryHash":"\#(secret.hash)","signupCode":"code"}"#)
        // The secret itself stays on the device.
        #expect(!request.bodyText.contains(secret.text))
        #expect(answer.token == Fixture.token(.a))
    }

    @Test func invitations() async throws {
        let id = Fixture.inviteId
        var result = try await request(answer: .ok(#"{"inviteId":"\#(id)","expiresAt":9}"#)) {
            _ = try await $0.createInvite(replacing: .b)
        }
        #expect(result.request.line == "POST /v1/invites")
        #expect(result.request.bodyText == #"{"replace":"b"}"#)
        #expect(result.request.headers["Authorization"] == Fixture.token(.a).authorizationHeader)

        result = try await request(
            answer: .ok(
                #"{"coupleId":"c","member":"b","deviceId":"d","token":"\#(Fixture.token(.b).text)","epoch":1}"#),
            token: nil
        ) {
            _ = try await $0.claimInvite(id: id, sealed: "sealed", recoverySecret: RecoverySecret())
        }
        #expect(result.request.line == "POST /v1/invites/claim")
        #expect(result.request.headers["Authorization"] == nil)

        result = try await request(answer: .ok(#"{"status":"open"}"#)) {
            #expect(try await $0.inviteProgress(id: id).status == .open)
        }
        #expect(result.request.line == "GET /v1/invites/\(id)?wait=20")
        #expect(result.request.timeout == 35)

        result = try await request(answer: .ok(#"{"status":"confirmed","epoch":2}"#)) {
            #expect(try await $0.confirmInvite(id: id).epoch == 2)
        }
        #expect(result.request.line == "POST /v1/invites/confirm")
        #expect(result.request.bodyText == #"{"inviteId":"\#(id)"}"#)

        result = try await request(answer: .ok(#"{"status":"cancelled"}"#)) { try await $0.cancelInvite(id: id) }
        #expect(result.request.line == "POST /v1/invites/cancel")
    }

    @Test func devices() async throws {
        let watch = Fixture.token(.a, .watch)
        let body = #"{"deviceId":"d","token":"\#(watch.text)","epoch":3}"#
        var result = try await request(answer: .ok(body)) { #expect(try await $0.addWatch().token == watch) }
        #expect(result.request.line == "POST /v1/devices")
        #expect(result.request.bodyText == #"{"kind":"watch"}"#)

        let secret = RecoverySecret()
        result = try await request(answer: .ok(body), token: nil) {
            #expect(try await $0.recover(coupleId: "c", member: .b, recoverySecret: secret).epoch == 3)
        }
        #expect(result.request.line == "POST /v1/recover")
        #expect(
            result.request.bodyText
                == #"{"coupleId":"c","device":{"kind":"phone"},"member":"b","recoverySecret":"\#(secret.text)"}"#)

        result = try await request(answer: .init(status: 204, body: "")) {
            try await $0.updatePush(PushRegistration(alert: .set(Data([1])), environment: .production))
        }
        #expect(result.request.line == "PUT /v1/devices/me/push")
        #expect(result.request.bodyText == #"{"alert":"01","environment":"production"}"#)

        result = try await request(answer: .init(status: 204, body: "")) { try await $0.deleteCouple() }
        #expect(result.request.line == "DELETE /v1/couple")
        #expect(result.request.body == nil)
    }

    @Test func events() async throws {
        let page = #"{"items":[],"latest":41,"stateRev":17,"now":5}"#
        var result = try await request(answer: .ok(page)) {
            #expect(try await $0.events(after: 41, wait: 25, stateRev: 17).latest == 41)
        }
        #expect(result.request.line == "GET /v1/events?after=41&limit=50&stateRev=17&wait=25")
        // The server may stay silent for the whole wait.
        #expect(result.request.timeout == 40)

        result = try await request(answer: .ok(page)) { _ = try await $0.events(after: 0) }
        #expect(result.request.line == "GET /v1/events?after=0&limit=50&wait=0")

        result = try await request(answer: .ok(#"{"seq":42}"#)) {
            let event = PostEventRequest(id: "i", epoch: 1, notify: .urgent, box: "b")
            #expect(try await $0.postEvent(event).seq == 42)
        }
        #expect(result.request.line == "POST /v1/events")

        result = try await request(answer: .init(status: 204, body: "")) { try await $0.postReceipts(ids: ["x"]) }
        #expect(result.request.line == "POST /v1/receipts")
    }

    @Test func stateLiveAndLocation() async throws {
        var result = try await request(answer: .ok(#"{"rev":3}"#)) {
            #expect(try await $0.putState(.mood, PutStateRequest(epoch: 1, at: 5, box: "b")).rev == 3)
        }
        #expect(result.request.line == "PUT /v1/state/mood")
        result = try await request(answer: .ok(#"{"rev":3,"slots":[]}"#)) { _ = try await $0.state(since: 2) }
        #expect(result.request.line == "GET /v1/state?since=2")
        result = try await request(answer: .init(status: 204, body: "")) { try await $0.deleteState(.location) }
        #expect(result.request.line == "DELETE /v1/state/location")

        result = try await request(answer: .init(status: 204, body: "")) {
            try await $0.postLive(session: "s", PostLiveRequest(n: 1, epoch: 1, box: "b"))
        }
        #expect(result.request.line == "POST /v1/live/s")
        result = try await request(answer: .ok(#"{"items":[],"cursor":4,"now":1}"#)) {
            _ = try await $0.live(session: "s", after: 4)
        }
        #expect(result.request.line == "GET /v1/live/s?after=4&wait=20")

        result = try await request(answer: .init(status: 202)) { try await $0.requestLocation() }
        #expect(result.request.line == "POST /v1/location/request")
        #expect(result.request.body == nil)
    }

    @Test func files() async throws {
        let sealed = Data([0, 255, 10])
        let upload = try await request(answer: .init(status: 204, body: "")) {
            try await $0.putBlob(id: "id", sealed)
        }
        #expect(upload.request.line == "PUT /v1/blobs/id")
        #expect(upload.request.body == sealed)
        #expect(upload.request.headers["Content-Type"] == "application/octet-stream")
        let download = try await request(answer: .ok("xyz")) { try await $0.blob(id: "id") }
        #expect(download.request.line == "GET /v1/blobs/id")
        #expect(download.answer == Data("xyz".utf8))

        // Too large files are not even sent.
        let transport = ScriptedTransport()
        await #expect(throws: APIError.tooLarge) {
            try await api(transport).putBlob(id: "id", Data(count: WireLimits.maximumBlobSize + 1))
        }
        #expect(await transport.requests.isEmpty)
    }

    @Test func identifiersCannotChangeTheAddress() async throws {
        let result = try await request(answer: .ok("x")) { try await $0.blob(id: "../couple?x=1#é") }
        #expect(result.request.url.absoluteString == "https://example.invalid/v1/blobs/..%2Fcouple%3Fx%3D1%23%C3%A9")
        for id in ["", ".", ".."] {
            await #expect(throws: APIError.badRequest("Invalid identifier")) {
                try await api(ScriptedTransport()).blob(id: id)
            }
        }
    }

    @Test func withoutAToken() async throws {
        let transport = ScriptedTransport()
        await #expect(throws: APIError.unauthorized) { try await api(transport, token: nil).couple() }
        #expect(await transport.requests.isEmpty)
    }

    // MARK: Errors

    @Test(arguments: [
        (400, "bad_request", APIError.badRequest("bad_request: text"), RetryAdvice.never),
        (401, "unauthorized", .unauthorized, .pairAgain),
        (403, "forbidden", .forbidden("forbidden: text"), .never),
        (404, "not_found", .notFound("not_found: text"), .never),
        (409, "conflict", .conflict("conflict: text"), .never),
        (410, "unpaired", .unpaired, .wipe),
        // A proxy that says "gone" must never delete the memories of two people.
        (410, "", .unexpected(status: 410), .backoff),
        (413, "too_large", .tooLarge, .never),
        (429, "rate_limited", .rateLimited(retryAfter: nil), .backoff),
        (500, "server_error", .server(status: 500), .backoff),
        (503, "", .server(status: 503), .backoff),
        (302, "", .unexpected(status: 302), .backoff),
    ])
    func errorTable(_ status: Int, _ code: String, _ error: APIError, _ advice: RetryAdvice) async {
        let transport = ScriptedTransport([.failure(status, code: code)])
        await #expect(throws: error) { try await api(transport).couple() }
        #expect(error.advice == advice)
    }

    @Test(arguments: [
        ("7", 7.0), ("1.5", 1.5), (" 3 ", 3), ("0", 0), ("99999999", 86_400), ("-1", nil), ("soon", nil),
        ("Wed, 21 Oct 2026 07:28:00 GMT", nil), ("nan", nil),
    ] as [(String, Double?)])
    func retryAfter(_ text: String, _ seconds: Double?) async {
        let transport = ScriptedTransport([.failure(429, code: "rate_limited", headers: ["retry-after": text])])
        await #expect(throws: APIError.rateLimited(retryAfter: seconds)) { try await api(transport).couple() }
        #expect(
            APIError.rateLimited(retryAfter: seconds).advice == (seconds.map { .after(seconds: $0) } ?? .backoff))
    }

    @Test func aPageOfSomebodyElse() async {
        // The login page of a hotel answers 200 to everything.
        let transport = ScriptedTransport([.ok("<html>Welcome</html>"), .init(status: 410, body: "<html>Gone</html>")])
        await #expect(throws: APIError.unreadableResponse) { try await api(transport).couple() }
        await #expect(throws: APIError.unexpected(status: 410)) { try await api(transport).couple() }
    }

    @Test func noConnection() async {
        struct Known: CustomNSError {
            static var errorDomain: String { "TestDomain" }
            var errorCode: Int { -7 }
        }
        let transport = ScriptedTransport([.noConnection(), .init(error: Known())])
        await #expect(throws: APIError.network("ConnectionLost")) { try await api(transport).couple() }
        await #expect(throws: APIError.network("TestDomain -7")) { try await api(transport).couple() }
        #expect(APIError.network("").advice == .backoff)
    }

    @Test func cancelling() async {
        let transport = ScriptedTransport()
        let api = api(transport)
        let task = Task { () -> APIError? in
            do throws(APIError) {
                _ = try await api.couple()
                return nil
            } catch {
                return error
            }
        }
        while await transport.requests.isEmpty { await Task.yield() }
        task.cancel()
        #expect(await task.value == .cancelled)
    }

    @Test func otherToken() async throws {
        let transport = ScriptedTransport([.ok("x")])
        _ = try await api(transport).with(token: Fixture.token(.a, .watch)).blob(id: "id")
        #expect(await transport.requests[0].headers["Authorization"] == Fixture.token(.a, .watch).authorizationHeader)
    }
}
