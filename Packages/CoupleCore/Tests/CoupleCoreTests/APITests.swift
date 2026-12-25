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
        let create = try await request(answer: .ok(#"{"inviteId":"\#(id)","expiresAt":9}"#)) {
            try await $0.createInvite(replacing: .b)
        }
        #expect(create.request.line == "POST /v1/invites")
        #expect(create.request.bodyText == #"{"replace":"b"}"#)
        #expect(create.request.headers["Authorization"] == Fixture.token(.a).authorizationHeader)
        #expect(create.answer == Invite(inviteId: id, expiresAt: 9))

        let registration =
            #"{"coupleId":"c","member":"b","deviceId":"d","token":"\#(Fixture.token(.b).text)","epoch":2}"#
        let claim = try await request(answer: .ok(registration), token: nil) {
            try await $0.claimInvite(id: id, sealed: "sealed", recoverySecret: RecoverySecret())
        }
        #expect(claim.request.line == "POST /v1/invites/claim")
        #expect(claim.request.headers["Authorization"] == nil)
        #expect(claim.answer.epoch == 2)

        let progress = try await request(answer: .ok(#"{"status":"open"}"#)) { try await $0.inviteProgress(id: id) }
        #expect(progress.request.line == "GET /v1/invites/\(id)?wait=20")
        #expect(progress.request.timeout == 35)
        #expect(progress.answer.status == .open)

        let confirm = try await request(answer: .ok(#"{"status":"confirmed","epoch":2}"#)) {
            try await $0.confirmInvite(id: id)
        }
        #expect(confirm.request.line == "POST /v1/invites/confirm")
        #expect(confirm.request.bodyText == #"{"inviteId":"\#(id)"}"#)
        #expect(confirm.answer.epoch == 2)

        let cancel = try await request(answer: .ok(#"{"status":"cancelled"}"#)) { try await $0.cancelInvite(id: id) }
        #expect(cancel.request.line == "POST /v1/invites/cancel")
    }

    @Test func devices() async throws {
        let watch = Fixture.token(.a, .watch)
        let body = #"{"deviceId":"d","token":"\#(watch.text)","epoch":3}"#
        let add = try await request(answer: .ok(body)) { try await $0.addWatch() }
        #expect(add.request.line == "POST /v1/devices")
        #expect(add.request.bodyText == #"{"kind":"watch"}"#)
        #expect(add.answer.token == watch)

        let secret = RecoverySecret()
        let recover = try await request(answer: .ok(body), token: nil) {
            try await $0.recover(coupleId: "c", member: .b, recoverySecret: secret)
        }
        #expect(recover.request.line == "POST /v1/recover")
        #expect(
            recover.request.bodyText
                == #"{"coupleId":"c","device":{"kind":"phone"},"member":"b","recoverySecret":"\#(secret.text)"}"#)
        #expect(recover.answer.epoch == 3)

        let push = try await request(answer: .init(status: 204, body: "")) {
            try await $0.updatePush(PushRegistration(alert: .set(Data([1])), environment: .production))
        }
        #expect(push.request.line == "PUT /v1/devices/me/push")
        #expect(push.request.bodyText == #"{"alert":"01","environment":"production"}"#)

        let delete = try await request(answer: .init(status: 204, body: "")) { try await $0.deleteCouple() }
        #expect(delete.request.line == "DELETE /v1/couple")
        #expect(delete.request.body == nil)
    }

    @Test func events() async throws {
        let page = #"{"items":[],"latest":41,"stateRev":17,"now":5}"#
        let long = try await request(answer: .ok(page)) { try await $0.events(after: 41, wait: 25, stateRev: 17) }
        #expect(long.request.line == "GET /v1/events?after=41&limit=50&stateRev=17&wait=25")
        // The server may stay silent for the whole wait.
        #expect(long.request.timeout == 40)
        #expect(long.answer.latest == 41)

        let quick = try await request(answer: .ok(page)) { try await $0.events(after: 0) }
        #expect(quick.request.line == "GET /v1/events?after=0&limit=50&wait=0")
        #expect(quick.request.timeout == 15)

        let post = try await request(answer: .ok(#"{"seq":42}"#)) {
            try await $0.postEvent(PostEventRequest(id: "i", epoch: 1, notify: .urgent, box: "b"))
        }
        #expect(post.request.line == "POST /v1/events")
        #expect(post.answer.seq == 42)

        let peek = try await request(answer: .ok(page)) { try await $0.peekEvents(after: 41) }
        #expect(peek.request.line == "GET /v1/events?after=41&limit=50&peek=1")
        #expect(peek.request.timeout == 15)
        #expect(peek.answer.latest == 41)

        let receipts = try await request(answer: .init(status: 204, body: "")) {
            try await $0.postReceipts(ids: ["x"])
        }
        #expect(receipts.request.line == "POST /v1/receipts")
    }

    /// What a notification extension does when the event was too large for the push.
    @Test func oneSingleEvent() async throws {
        let box = try Fixture.keys().seal(CoupleEvent(at: 0, body: .note("large")), id: "e", from: .b)
        let event = #"{"seq":42,"kind":"event","id":"e","sender":"b","epoch":1,"notify":"message","box":"\#(box)","at":1}"#
        func answer(_ item: String) -> ScriptedTransport.Answer {
            .ok(#"{"items":[\#(item)],"latest":99,"stateRev":0,"now":5}"#)
        }
        let result = try await request(answer: answer(event)) { try await $0.event(seq: 42) }
        #expect(result.request.line == "GET /v1/events?after=41&limit=1&peek=1")
        let sealed = try #require(result.answer)
        #expect(try Fixture.keys().open(sealed).body == .note("large"))
        // The server has forgotten it and answers with whatever comes next, or it is something else.
        let receipt = #"{"seq":42,"kind":"receipt","eventId":"x","device":"phone","at":1}"#
        for (item, seq) in [(event, 41), ("", 42), (receipt, 42)] as [(String, Int64)] {
            let other = try await request(answer: answer(item)) { try await $0.event(seq: seq) }
            #expect(other.answer == nil)
        }
    }

    @Test func stateLiveAndLocation() async throws {
        let put = try await request(answer: .ok(#"{"rev":3}"#)) {
            try await $0.putState(.mood, PutStateRequest(epoch: 1, at: 5, box: "b"))
        }
        #expect(put.request.line == "PUT /v1/state/mood")
        #expect(put.answer.rev == 3)
        let get = try await request(answer: .ok(#"{"rev":3,"slots":[]}"#)) { try await $0.state(since: 2) }
        #expect(get.request.line == "GET /v1/state?since=2")
        let delete = try await request(answer: .ok(#"{"rev":4}"#)) { try await $0.deleteState(.location, at: 77) }
        #expect(delete.request.line == "DELETE /v1/state/location?at=77")

        let send = try await request(answer: .init(status: 204, body: "")) {
            try await $0.postLive(session: "s", PostLiveRequest(n: 1, epoch: 1, box: "b"))
        }
        #expect(send.request.line == "POST /v1/live/s")
        let receive = try await request(answer: .ok(#"{"items":[],"cursor":4,"now":1}"#)) {
            try await $0.live(session: "s", after: 4)
        }
        #expect(receive.request.line == "GET /v1/live/s?after=4&wait=20")

        let locate = try await request(answer: .init(status: 202)) { try await $0.requestLocation() }
        #expect(locate.request.line == "POST /v1/location/request")
        #expect(locate.request.body == nil)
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
        (409, "stale_epoch", .staleEpoch, .renewKey),
        (409, "stale_settings", .staleSettings, .renewSettings),
        (410, "unpaired", .unpaired, .wipe),
        // A proxy that says "gone" must never delete the memories of two people.
        (410, "", .unexpected(status: 410), .backoff),
        // Without a code the answer is not from our server, so nothing is final.
        (400, "", .unexpected(status: 400), .backoff),
        (401, "", .unexpected(status: 401), .backoff),
        (403, "", .unexpected(status: 403), .backoff),
        (404, "", .unexpected(status: 404), .backoff),
        (409, "", .unexpected(status: 409), .backoff),
        (413, "", .unexpected(status: 413), .backoff),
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
