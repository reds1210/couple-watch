import Foundation
import Testing

@testable import CoupleCore

private func decode<Value: Decodable>(_ type: Value.Type, _ json: String) throws -> Value {
    try WireJSON.decode(type, from: Data(json.utf8))
}

private func decode<Value: Decodable>(_ json: String) throws -> Value {
    try decode(Value.self, json)
}

/// The JSON text with sorted keys.
private func json(_ value: some Encodable) throws -> String {
    String(decoding: try WireJSON.encode(value), as: UTF8.self)
}

@Suite struct BinaryTextTests {
    @Test func base64URLRoundTrip() throws {
        for count in 0...70 {
            let bytes = Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 73 &+ count) })
            let text = Base64URL.encode(bytes)
            let usual = bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            #expect(text == usual)
            #expect(Base64URL.decode(text) == bytes)
        }
        #expect(Base64URL.encode([0xFB, 0xFF]) == "-_8")
    }

    @Test(arguments: ["A", "AAAAA", "AA==", "A A", "AA+A", "AA/A", "AB", "AAB", "AA\n", "é"])
    func base64URLIsStrict(_ text: String) {
        #expect(Base64URL.decode(text) == nil)
    }

    @Test func hex() {
        #expect(Hex.encode([0, 15, 255]) == "000fff")
        #expect(Hex.decode("000FfF") == Data([0, 15, 255]))
        #expect(Hex.decode("") == Data())
        for text in ["0", "0g", "é1", " 0"] { #expect(Hex.decode(text) == nil) }
    }

    @Test func identifiers() {
        let id = WireID.uuid()
        #expect(id != WireID.uuid())
        #expect(id == id.lowercased())
        #expect(UUID(uuidString: id) != nil)
        #expect(WireID.isSixteenBytes(WireID.session()))
        #expect(!WireID.isSixteenBytes(WireID.session() + "A"))
        #expect(WireID.coupleId(ofInvite: Fixture.inviteId) == Fixture.coupleId)
        #expect(WireID.coupleId(ofInvite: Fixture.coupleId) == nil)
    }
}

@Suite struct TimeTests {
    @Test func timestamps() throws {
        #expect(try decode(Timestamp.self, "1798214576742") == 1_798_214_576_742)
        #expect(try decode(Timestamp.self, "1798214576742.0") == 1_798_214_576_742)
        #expect(try json(Timestamp(1_798_214_576_742)) == "1798214576742")
        #expect(throws: (any Error).self) { try decode(Timestamp.self, "\"1\"") }
        #expect(throws: (any Error).self) { try decode(Timestamp.self, "null") }

        let time: Timestamp = 1_798_214_576_742
        #expect(Timestamp(time.date) == time)
        #expect(time + 258 - time == 258)
        #expect(time - 742 == 1_798_214_576_000)
        #expect(time < time + 1)
    }

    @Test func timestampsNeverOverflow() {
        let last = Timestamp(.max)
        let first = Timestamp(.min)
        #expect(last + .max == last)
        #expect(first - .max == first)
        #expect(first + .min == first)
        #expect(last - .min == last)
        #expect(last - first == 17_280_000_000_000_000)
        #expect(Timestamp(Date(timeIntervalSince1970: .nan)) == 0)
        #expect(Timestamp(Date(timeIntervalSince1970: .infinity)) == last)
    }

    @Test func calendarDays() throws {
        let day = try #require(CalendarDay("2026-12-26"))
        #expect((day.year, day.month, day.day) == (2026, 12, 26))
        #expect(day.text == "2026-12-26")
        #expect(day.adding(days: 6).text == "2027-01-01")
        #expect(CalendarDay(year: 1970, month: 1, day: 1)?.dayNumber == 0)
        #expect(CalendarDay("2024-02-29")?.adding(days: 366).text == "2025-03-01")
        #expect(try json(day) == "\"2026-12-26\"")
        #expect(try decode(CalendarDay.self, "\"2026-12-26\"") == day)
    }

    @Test(arguments: [
        "", "2026-1-01", "2026-13-01", "2026-00-10", "2025-02-29", "2026-02-30", "2026-04-31", "26-01-01",
        "2026-01-01T", "2026/01/01", "+026-01-01", "2026--1-01", "0000-01-01", "2026-01-00",
    ])
    func impossibleDays(_ text: String) {
        #expect(CalendarDay(text) == nil)
    }

    @Test func everyDayRoundTrips() throws {
        // 1583 to 2400 in steps that reach every kind of day.
        var day = try #require(CalendarDay(year: 1583, month: 1, day: 1))
        let end = try #require(CalendarDay(year: 2400, month: 12, day: 31))
        var previous = day.adding(days: -1)
        while day <= end {
            #expect(CalendarDay(year: day.year, month: day.month, day: day.day) == day)
            #expect(CalendarDay(day.text) == day)
            #expect(day - previous == day.dayNumber - previous.dayNumber)
            previous = day
            day = day.adding(days: 13)
        }
    }

    @Test func agreesWithFoundation() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        for number in stride(from: -5_000, to: 40_000, by: 37) {
            let day = CalendarDay(dayNumber: number)
            let date = Date(timeIntervalSince1970: Double(number) * 86_400)
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            #expect(day.year == parts.year && day.month == parts.month && day.day == parts.day)
        }
    }

    @Test func dayOfATimeDependsOnTheTimeZone() throws {
        // 2026-12-26 16:30 UTC
        let time = Timestamp(try #require(CalendarDay("2026-12-26")).dayNumber.milliseconds + 59_400_000)
        #expect(CalendarDay(time, in: try #require(TimeZone(identifier: "UTC"))).text == "2026-12-26")
        #expect(CalendarDay(time, in: try #require(TimeZone(identifier: "Asia/Taipei"))).text == "2026-12-27")
        #expect(CalendarDay(-1, in: try #require(TimeZone(identifier: "UTC"))).text == "1969-12-31")
        #expect(TimeOfDay(time, in: try #require(TimeZone(identifier: "Asia/Taipei"))).text == "00:30")
        #expect(TimeOfDay(-1, in: try #require(TimeZone(identifier: "UTC"))).text == "23:59")
    }

    @Test func timesOfDay() throws {
        let time = try #require(TimeOfDay("23:05"))
        #expect((time.hour, time.minute, time.minutes) == (23, 5, 1385))
        #expect(time.text == "23:05")
        #expect(try json(time) == "\"23:05\"")
        for text in ["", "24:00", "12:60", "1:00", "01:0", "01:000", "-1:00", "01-00", "01:00:00"] {
            #expect(TimeOfDay(text) == nil, "\(text)")
        }
    }
}

extension Int {
    /// Milliseconds of this many days.
    fileprivate var milliseconds: Milliseconds { Milliseconds(self) * 86_400_000 }
}

@Suite struct PairingMessageTests {
    @Test func registration() throws {
        let token = Fixture.token(.a).text
        let answer: Registration = try decode(
            """
            {"coupleId":"\(Fixture.coupleId)","member":"a","deviceId":"d","token":"\(token)","epoch":1,"new":true}
            """)
        #expect(answer.token == Fixture.token(.a))
        #expect(answer.member == .a)
        #expect(throws: (any Error).self) {
            let _: Registration = try decode(
                #"{"coupleId":"c","member":"a","deviceId":"d","token":"nonsense","epoch":1}"#)
        }
        #expect(
            try json(
                CreateCoupleRequest(signupCode: "code", recoveryHash: "hash", device: .init(kind: .phone)))
                == #"{"device":{"kind":"phone"},"recoveryHash":"hash","signupCode":"code"}"#)
    }

    @Test func invites() throws {
        #expect(try json(CreateInviteRequest()) == "{}")
        #expect(try json(CreateInviteRequest(replace: .b)) == #"{"replace":"b"}"#)
        #expect(try decode(Invite.self, #"{"inviteId":"i","expiresAt":5}"#) == Invite(inviteId: "i", expiresAt: 5))
        #expect(
            try decode(InviteProgress.self, #"{"status":"claimed","sealed":"x"}"#)
                == InviteProgress(status: .claimed, sealed: "x"))
        #expect(try decode(InviteProgress.self, #"{"status":"open"}"#) == InviteProgress(status: .open))
        #expect(
            try decode(InviteConfirmation.self, #"{"status":"confirmed","epoch":2}"#)
                == InviteConfirmation(status: .confirmed, epoch: 2))
        #expect(try json(InviteReference(inviteId: "i")) == #"{"inviteId":"i"}"#)
    }

    @Test func devices() throws {
        #expect(try json(AddDeviceRequest(kind: .watch)) == #"{"kind":"watch"}"#)
        let token = Fixture.token(.a, .watch)
        let answer: DeviceRegistration = try decode(#"{"deviceId":"d","token":"\#(token.text)"}"#)
        #expect(answer == DeviceRegistration(deviceId: "d", token: token))
    }

    @Test func pushTokens() throws {
        let registration = PushRegistration(
            alert: .set(Data([0xAB, 0x01])), widgets: .remove, liveStart: .keep, environment: .sandbox)
        let text = try json(registration)
        #expect(text == #"{"alert":"ab01","environment":"sandbox","widgets":null}"#)
        #expect(try decode(PushRegistration.self, text) == registration)
        #expect(throws: (any Error).self) {
            try decode(PushRegistration.self, #"{"alert":"xyz","environment":"sandbox"}"#)
        }
    }

    @Test func coupleInfo() throws {
        let info: CoupleInfo = try decode(
            """
            {"member":"b","epoch":3,"paired":true,"now":9,
             "partner":{"devices":[{"kind":"phone","lastSeenAt":7},{"kind":"ring"},{"kind":"watch","lastSeenAt":null}]}}
            """)
        #expect(info.partnerDevices == [.init(kind: .phone, lastSeenAt: 7), .init(kind: .watch)])
        #expect(try decode(CoupleInfo.self, try json(info)) == info)
        let alone: CoupleInfo = try decode(#"{"member":"a","epoch":1,"paired":false,"partner":null,"now":9}"#)
        #expect(alone.partnerDevices.isEmpty)
    }

    @Test func whetherThePartnerHasTheAppOpen() {
        func info(_ phone: Timestamp?, _ watch: Timestamp?) -> CoupleInfo {
            CoupleInfo(
                member: .a, epoch: 1, paired: true,
                partnerDevices: [.init(kind: .phone, lastSeenAt: phone), .init(kind: .watch, lastSeenAt: watch)],
                now: 100_000)
        }
        #expect(info(100_000, nil).isPartnerActive)
        #expect(info(1, 70_000).isPartnerActive)
        #expect(!info(69_999, 1).isPartnerActive)
        #expect(!info(nil, nil).isPartnerActive)
    }
}

@Suite struct SyncMessageTests {
    /// The example of section 5.
    @Test func eventsPage() throws {
        let page: EventsPage = try decode(
            """
            { "items": [
                {"seq":42,"kind":"event","id":"e","sender":"a","epoch":1,"notify":"touch","box":"b","at":1798214576742},
                {"seq":43,"kind":"receipt","eventId":"e","device":"watch","at":1798214577100}
              ],
              "latest": 43, "stateRev": 17, "now": 1798214577200 }
            """)
        #expect(
            page.items == [
                .event(
                    SealedEvent(seq: 42, id: "e", sender: .a, epoch: 1, notify: .touch, box: "b", at: 1_798_214_576_742)),
                .receipt(Receipt(seq: 43, eventId: "e", device: .watch, at: 1_798_214_577_100)),
            ])
        #expect((page.latest, page.stateRev, page.now) == (43, 17, 1_798_214_577_200))
        #expect(try decode(EventsPage.self, try json(page)) == page)
    }

    @Test func entriesOfNewerVersionsDoNotBlockThePage() throws {
        let page: EventsPage = try decode(
            """
            {"latest":5,"stateRev":0,"now":0,"extra":[],"items":[
              {"seq":1,"kind":"reaction","to":"x"},
              {"seq":2,"kind":"event","id":"broken"},
              {"seq":3},
              {"seq":4,"kind":"event","id":"e","sender":"b","epoch":1,"notify":"whisper","box":"b","at":1},
              {"seq":5,"kind":"receipt","eventId":"e","device":"ring","at":1}]}
            """)
        #expect(page.items.map(\.seq) == [1, 2, 3, 4, 5])
        #expect(page.items[0] == .unknown(seq: 1, kind: "reaction"))
        #expect(page.items[1] == .unknown(seq: 2, kind: "event"))
        #expect(page.items[2] == .unknown(seq: 3, kind: ""))
        guard case .event(let event) = page.items[3], case .receipt(let receipt) = page.items[4] else {
            Issue.record("Wrong kinds")
            return
        }
        #expect(event.notify == nil)
        #expect(receipt.device == nil)
        #expect(try decode(EventsPage.self, try json(page)) == page)
    }

    @Test func statePage() throws {
        let page: StatePage = try decode(
            """
            {"rev":9,"slots":[
              {"sender":"b","slot":"health","rev":7,"epoch":1,"at":5,"box":"x"},
              {"sender":"b","slot":"weather","rev":8,"epoch":1,"at":5,"box":"x"},
              {"sender":"b","slot":"location","rev":9,"epoch":1,"at":6,"box":null,"deleted":true},
              {"sender":"a","slot":"mood","rev":6,"deleted":true}]}
            """)
        #expect(page.rev == 9)
        #expect(
            page.slots == [
                SealedState(sender: .b, slot: .health, rev: 7, epoch: 1, at: 5, box: "x"),
                SealedState(sender: .b, slot: .location, rev: 9, epoch: 1, at: 6, box: nil),
                SealedState(sender: .a, slot: .mood, rev: 6, epoch: 0, at: 0, box: nil),
            ])
        #expect(page.slots.map(\.isDeleted) == [false, true, true])
        #expect(try decode(StatePage.self, try json(page)) == page)
    }

    @Test func livePage() throws {
        let page: LivePage = try decode(
            #"{"items":[{"c":12,"sender":"b","n":7,"epoch":1,"box":"x","at":3},{"c":13}],"cursor":13,"now":4}"#)
        #expect(page.items == [SealedLiveItem(cursor: 12, sender: .b, n: 7, epoch: 1, box: "x", at: 3)])
        #expect(page.cursor == 13)
        #expect(try decode(LivePage.self, try json(page)) == page)
    }

    @Test func requests() throws {
        #expect(
            try json(PostEventRequest(id: "i", epoch: 1, notify: .touch, box: "b"))
                == #"{"box":"b","epoch":1,"id":"i","notify":"touch"}"#)
        #expect(
            try json(PostEventRequest(id: "i", epoch: 1, notify: .touch, later: 1_798_241_400_000, box: "b"))
                == #"{"box":"b","epoch":1,"id":"i","later":1798241400000,"notify":"touch"}"#)
        #expect(try json(PutStateRequest(epoch: 1, at: 5, box: "b")) == #"{"at":5,"box":"b","epoch":1}"#)
        #expect(
            try json(PutStateRequest(epoch: 1, at: 5, settings: 4, box: "b"))
                == #"{"at":5,"box":"b","epoch":1,"settings":4}"#)
        #expect(try json(PostLiveRequest(n: 7, epoch: 1, box: "b")) == #"{"box":"b","epoch":1,"n":7}"#)
        #expect(try json(PostReceiptsRequest(ids: ["a"])) == #"{"ids":["a"]}"#)
    }

    @Test func pushEvent() throws {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["mutable-content": 1],
            "e": ["seq": 42, "id": "i", "s": "a", "ep": 1, "b": "box"] as [String: Any],
        ]
        #expect(PushEvent(userInfo: userInfo) == PushEvent(seq: 42, id: "i", sender: .a, epoch: 1, box: "box"))
        let large: [AnyHashable: Any] = ["e": ["seq": 42, "id": "i", "s": "a", "ep": 1] as [String: Any]]
        #expect(PushEvent(userInfo: large)?.box == nil)
        #expect(PushEvent(userInfo: large)?.id == "i")
        #expect(PushEvent(userInfo: large)?.count == nil)
        // The notification in the morning stands for several events.
        let morning: [AnyHashable: Any] = ["e": ["seq": 42, "id": "i", "s": "a", "ep": 1, "c": 3, "at": 7] as [String: Any]]
        #expect(PushEvent(userInfo: morning) == PushEvent(seq: 42, id: "i", sender: .a, epoch: 1, box: nil, count: 3))
        #expect(PushEvent(userInfo: [:]) == nil)
        #expect(PushEvent(userInfo: ["e": "text"]) == nil)
        #expect(PushEvent(userInfo: ["e": ["id": "i"]]) == nil)
    }
}

@Suite struct EventBodyTests {
    private func body(_ type: String, _ content: String) throws -> EventBody {
        try CoupleEvent(plaintext: Data(#"{"v":1,"type":"\#(type)","at":5,"body":\#(content)}"#.utf8)).body
    }

    private func text(_ body: EventBody) throws -> String {
        String(decoding: try CoupleEvent(at: 5, body: body).plaintext(), as: UTF8.self)
    }

    @Test func touch() throws {
        let pattern = try #require(TouchPattern(taps: [0, 180, 900]))
        #expect(try body("touch", #"{"p":[0,180,900]}"#) == .touch(TouchBody(pattern: pattern)))
        #expect(
            try body("touch", #"{"p":[0,180,900],"re":"x","new":1}"#)
                == .touch(TouchBody(pattern: pattern, replyTo: "x")))
        #expect(
            try text(.touch(TouchBody(pattern: pattern)))
                == #"{"at":5,"body":{"p":[0,180,900]},"type":"touch","v":1}"#)
        #expect(throws: (any Error).self) { try body("touch", #"{"p":[]}"#) }
    }

    @Test func beat() throws {
        let clip = try #require(BeatClip(rates: [72, 73]))
        #expect(try body("beat", #"{"bpm":[72,73.0],"step":1000}"#) == .beat(clip))
        #expect(try text(.beat(clip)) == #"{"at":5,"body":{"bpm":[72,73],"step":1000},"type":"beat","v":1}"#)
        #expect(throws: (any Error).self) { try body("beat", #"{"bpm":[72],"step":0}"#) }
    }

    @Test func live() throws {
        #expect(try body("live", #"{"s":"x","k":"heart"}"#) == .live(LiveInvitation(session: "x", kind: .heart)))
        #expect(
            try body("live", #"{"s":"x","k":"dance"}"#)
                == .live(LiveInvitation(session: "x", kind: LiveKind(rawValue: "dance"))))
        #expect(WireID.isSixteenBytes(LiveInvitation(kind: .hold).session))
        let date = EventBody.live(LiveInvitation(session: "x", kind: .date))
        #expect(try body("live", #"{"s":"x","k":"date"}"#) == date)
        #expect(try text(date) == #"{"at":5,"body":{"k":"date","s":"x"},"type":"live","v":1}"#)
    }

    @Test func mood() throws {
        #expect(try body("mood", #"{"m":"calm"}"#) == .mood(MoodBody(mood: .calm)))
        #expect(try body("mood", #"{"m":"calm","t":""}"#) == .mood(MoodBody(mood: .calm)))
        guard case .mood(let newer) = try body("mood", #"{"m":"dreamy","t":"zzz"}"#) else {
            Issue.record("Not a mood")
            return
        }
        #expect(!newer.mood.isKnown)
        #expect(newer.text == "zzz")
        #expect(Mood.all.count == 12)
        #expect(Set(Mood.all).count == 12)
        #expect(Mood.all.allSatisfy { $0.isKnown })
        // Sixty characters, not sixty bytes, and never half an emoji.
        let long = MoodBody(mood: .miss, text: String(repeating: "👩‍❤️‍👨", count: 61))
        #expect(long.text == String(repeating: "👩‍❤️‍👨", count: 60))
    }

    @Test func voice() throws {
        #expect(
            try body("voice", #"{"blob":"b","ms":5300,"w":[12,40,88]}"#)
                == .voice(VoiceBody(blobId: "b", duration: 5_300, outline: [12, 40, 88])))
        #expect(try body("voice", #"{"blob":"b","ms":5300}"#) == .voice(VoiceBody(blobId: "b", duration: 5_300)))
        #expect(
            try text(.voice(VoiceBody(blobId: "b", duration: 5_300)))
                == #"{"at":5,"body":{"blob":"b","ms":5300},"type":"voice","v":1}"#)
        // A damaged outline must not cost the message.
        #expect(
            try body("voice", #"{"blob":"b","ms":99999,"w":"loud"}"#)
                == .voice(VoiceBody(blobId: "b", duration: 30_000)))
    }

    @Test func voiceOutline() {
        #expect(VoiceBody(blobId: "b", duration: 1, outline: [-5, 50, 130]).outline == [0, 50, 100])
        #expect(VoiceBody(blobId: "b", duration: 1, outline: []).outline == nil)
        var levels = [Int](repeating: 10, count: 700)
        levels[350] = 90
        let outline = VoiceBody(blobId: "b", duration: 1, outline: levels).outline
        #expect(outline?.count == 60)
        #expect(outline?.filter { $0 == 90 }.count == 1)
        #expect(outline?[30] == 90)
        #expect(VoiceBody(blobId: "b", duration: 1, outline: Array(0..<61)).outline?.last == 60)
    }

    @Test func arriveAndAlert() throws {
        #expect(
            try body("arrive", #"{"place":"home","name":"家"}"#) == .arrive(ArrivalBody(place: "home", name: "家")))
        #expect(
            try body("alert", #"{"k":"hr.high","v":132,"at":7}"#)
                == .alert(AlertBody(kind: .highHeartRate, value: 132, measuredAt: 7)))
        #expect(
            try body("alert", #"{"k":"fall","at":7}"#) == .alert(AlertBody(kind: .fall, measuredAt: 7)))
        #expect(try body("alert", #"{"k":"storm","at":7}"#) != .unknown(type: "alert"))
    }

    @Test func doodle() throws {
        let doodle = Doodle(
            aspectRatio: 838,
            strokes: [
                Doodle.Stroke(
                    color: .red, width: 6,
                    points: [Doodle.Point(x: 1, y: 2, time: 0), Doodle.Point(x: 1000, y: 5, time: 30)])
            ])
        let content = #"{"ar":838,"s":[{"c":1,"p":[1,2,0,1000,5,30],"w":6}]}"#
        #expect(try body("doodle", content) == .doodle(doodle))
        #expect(try text(.doodle(doodle)) == #"{"at":5,"body":\#(content),"type":"doodle","v":1}"#)
    }

    @Test func unknownTypesAndVersions() throws {
        #expect(try body("card", #"{"anything":[1]}"#) == .unknown(type: "card"))
        #expect(try CoupleEvent(plaintext: Data(#"{"type":"dance","at":5}"#.utf8)).body == .unknown(type: "dance"))
        // The same type in a newer format may mean something else.
        let newer = #"{"v":2,"type":"touch","at":5,"body":{"p":[0]}}"#
        #expect(try CoupleEvent(plaintext: Data(newer.utf8)).body == .unknown(type: "touch"))
        #expect(throws: (any Error).self) { try CoupleEvent(at: 5, body: .unknown(type: "card")).plaintext() }
        #expect(throws: (any Error).self) { try CoupleEvent(plaintext: Data(#"{"at":5}"#.utf8)) }
    }

    @Test func notifyKinds() throws {
        let doodle = Doodle(aspectRatio: 1000, strokes: [])
        #expect(EventBody.touch(TouchBody(pattern: .single)).defaultNotify == .touch)
        #expect(EventBody.live(LiveInvitation(kind: .heart)).defaultNotify == .touch)
        #expect(EventBody.doodle(doodle).defaultNotify == .message)
        #expect(EventBody.alert(AlertBody(kind: .fall, measuredAt: 0)).defaultNotify == .urgent)
        #expect(EventBody.unknown(type: "card").defaultNotify == nil)
        #expect(NotifyKind.allCases.filter(\.respectsQuietHours) == [.touch, .message])
    }

    @Test func switchesForEvents() {
        #expect(EventBody.alert(AlertBody(kind: .fall, measuredAt: 0)).sharingItem == .alert)
        #expect(EventBody.arrive(ArrivalBody(place: "home", name: "x")).sharingItem == .location)
        #expect(EventBody.touch(TouchBody(pattern: .single)).sharingItem == nil)
        #expect(EventBody.live(LiveInvitation(kind: .date)).sharingItem == nil)
    }
}

@Suite struct LiveMessageTests {
    @Test(arguments: [
        (#"{"at":0,"k":"join"}"#, LiveMessage.join(at: 0)),
        (#"{"at":0,"k":"later"}"#, .later(at: 0)),
        (#"{"at":0,"bpm":72,"k":"hr"}"#, .heartRate(bpm: 72, at: 0)),
        (#"{"at":0,"down":true,"k":"hold"}"#, .hold(isDown: true, at: 0)),
        (
            #"{"k":"breathe","p":[4000,2000,6000],"start":0}"#,
            .breathe(BreathPlan(start: 0, pattern: [4_000, 2_000, 6_000])!)
        ),
        (
            #"{"at":0,"bpm":130,"k":"move","kcal":88,"m":1520}"#,
            .move(bpm: 130, meters: 1_520, kilocalories: 88, at: 0)
        ),
        (#"{"at":0,"k":"cheer"}"#, .cheer(at: 0)),
        (#"{"k":"bye"}"#, .bye),
    ])
    func roundTrip(_ text: String, _ message: LiveMessage) throws {
        #expect(try LiveMessage(plaintext: Data(text.utf8)) == message)
        #expect(String(decoding: try message.plaintext(), as: UTF8.self) == text)
    }

    @Test func unknownAndDamaged() throws {
        #expect(try LiveMessage(plaintext: Data(#"{"k":"wave","x":1}"#.utf8)) == .unknown(kind: "wave"))
        #expect(throws: (any Error).self) { try LiveMessage.unknown(kind: "wave").plaintext() }
        for text in [#"{"k":"hr"}"#, #"{"k":"join"}"#, #"{"bpm":70}"#, #"{"k":"breathe","start":0,"p":[0,0,0]}"#] {
            #expect(throws: (any Error).self) { try LiveMessage(plaintext: Data(text.utf8)) }
        }
        #expect(
            try LiveMessage(plaintext: Data(#"{"k":"hr","bpm":71.6,"at":1.0}"#.utf8)) == .heartRate(bpm: 72, at: 1))
    }
}
