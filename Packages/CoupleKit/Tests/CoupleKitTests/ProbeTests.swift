import Foundation
import Testing
@testable import CoupleKit

struct ProbeLogTests {
    @Test func appendsOneLinePerEntry() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = ProbeLog(directory: directory, source: "Test")
        log.write(.network, "first", at: Date(timeIntervalSince1970: 0.25))
        log.write(.push, "second", at: Date(timeIntervalSince1970: 1))
        #expect(log.text() == """
            1970-01-01T00:00:00.250Z Test network first
            1970-01-01T00:00:01.000Z Test push second

            """)
        log.clear()
        #expect(log.text().isEmpty)
    }
}

struct PushArrivalTests {
    @Test func readsEventAndServerTime() {
        let event: [String: Any] = ["id": "abc", "at": 1_798_214_576_742]
        let arrival = PushArrival(userInfo: ["e": event])
        #expect(arrival.eventID == "abc")
        #expect(arrival.sentAt == Date(timeIntervalSince1970: 1_798_214_576.742))
    }

    @Test func worksWithoutServerTime() {
        let arrival = PushArrival(userInfo: ["e": ["id": "abc"]])
        #expect(arrival.sentAt == nil)
    }
}

struct ProbeNetworkSettingsTests {
    @Test(arguments: ["", "example.com", "http://example.com", "https://"])
    func rejectsEverythingButHTTPS(base: String) {
        #expect(ProbeNetworkSettings(baseURL: base).url(for: "/healthz") == nil)
    }

    @Test func joinsPathAndQuery() {
        let settings = ProbeNetworkSettings(baseURL: "https://example.com")
        #expect(settings.url(for: settings.pollPath)?.absoluteString == "https://example.com/healthz?wait=25")
    }
}
