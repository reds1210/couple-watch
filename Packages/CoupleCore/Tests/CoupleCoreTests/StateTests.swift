import Foundation
import Testing

@testable import CoupleCore

private func state(_ slot: Slot, _ json: String) throws -> StateBody {
    try StateBody(slot: slot, plaintext: Data(json.utf8))
}

private func text(_ state: StateBody) throws -> String {
    String(decoding: try state.plaintext(), as: UTF8.self)
}

private func day(_ text: String) throws -> CalendarDay {
    try #require(CalendarDay(text))
}

@Suite struct HealthSnapshotTests {
    /// The example of section 9, with invented times.
    private let example = """
        { "v":1,
          "hr":{"v":72,"at":1}, "rhr":{"v":58,"at":2}, "hrv":{"v":45,"k":"rmssd","at":3},
          "spo2":{"v":97,"at":4}, "resp":{"v":14.5,"at":5}, "temp":{"v":0.2,"at":6},
          "sleep":{"start":0,"end":7,"core":258,"deep":64,"rem":110,"awake":10,"st":[["c",35],["d",42],["r",21]]},
          "steps":{"v":6120,"at":8}, "hours":{"d":"2026-12-26","steps":[0,0,120],"at":9},
          "rings":{"move":[320,500],"ex":[20,30],"stand":[8,12],"at":10},
          "noise":{"v":61,"at":11}, "light":{"v":34,"at":12} }
        """

    private func snapshot(_ json: String) throws -> HealthSnapshot {
        guard case .health(let snapshot) = try state(.health, json) else {
            throw CoupleCryptoError.unreadableContent
        }
        return snapshot
    }

    @Test func readsEveryItem() throws {
        let health = try snapshot(example)
        #expect(health.heartRate == HealthValue(72, at: 1))
        #expect(health.restingHeartRate == HealthValue(58, at: 2))
        #expect(health.heartRateVariability == HeartRateVariability(45, method: .rmssd, at: 3))
        #expect(health.bloodOxygen == HealthValue(97, at: 4))
        #expect(health.respiratoryRate == HealthValue(14.5, at: 5))
        #expect(health.temperature == HealthValue(0.2, at: 6))
        #expect(health.sleep?.minutesAsleep == 432)
        #expect(health.sleep?.parts == [.init(.core, minutes: 35), .init(.deep, minutes: 42), .init(.rem, minutes: 21)])
        #expect(health.steps == HealthValue(6_120, at: 8))
        #expect(health.hourlySteps == HourlySteps(day: try day("2026-12-26"), steps: [0, 0, 120], at: 9))
        #expect(health.rings?.move == .init(320, of: 500))
        #expect(health.rings?.exercise == .init(20, of: 30))
        #expect(health.rings?.stand.fraction == 8.0 / 12)
        #expect(health.noise == HealthValue(61, at: 11))
        #expect(health.daylight == HealthValue(34, at: 12))
        #expect(health.items == Set(HealthItem.allCases))
        #expect(try snapshot(text(.health(health))) == health)
    }

    @Test func oneDamagedItemDoesNotHideTheOthers() throws {
        let health = try snapshot(
            """
            {"v":3,"hr":{"v":"many","at":1},"rhr":58,"spo2":{"v":97},"temp":null,"mood":{},
             "hours":{"d":"yesterday","steps":[],"at":1},"steps":{"v":5,"at":2},"rings":{"move":[1],"at":1}}
            """)
        #expect(health.items == [.steps])
        #expect(health.hourlySteps == nil)
        #expect(try snapshot("{}").isEmpty)
        #expect(throws: (any Error).self) { try snapshot("[]") }
    }

    @Test func missingItemsAreNotWritten() throws {
        var health = HealthSnapshot()
        health.heartRate = HealthValue(72, at: 1_798_214_570_000)
        #expect(try text(.health(health)) == #"{"hr":{"at":1798214570000,"v":72},"v":1}"#)
    }

    @Test func hourlyStepsAlwaysHaveADay() throws {
        let today = try day("2026-12-26")
        #expect(HourlySteps(day: today, steps: [], at: 0).steps == [Int](repeating: 0, count: 24))
        #expect(HourlySteps(day: today, steps: [Int](repeating: 5, count: 30), at: 0).steps.count == 24)
        #expect(HourlySteps(day: today, steps: [-3, 4], at: 0).steps.prefix(3) == [0, 4, 0])
        let decoded = try WireJSON.decode(
            HourlySteps.self, from: Data(#"{"d":"2026-12-26","steps":[1.0,2,99999999999],"at":3}"#.utf8))
        #expect(decoded.steps.prefix(4) == [1, 2, 1_000_000, 0])
    }

    @Test func sleepLength() throws {
        let hour: Milliseconds = 3_600_000
        // Without stages the time in bed counts, minus the time awake.
        #expect(SleepSummary(start: 0, end: Timestamp(8 * hour), awake: 20).minutesAsleep == 460)
        #expect(SleepSummary(start: 0, end: Timestamp(8 * hour), core: 200, awake: 20).minutesAsleep == 200)
        #expect(SleepSummary(start: Timestamp(hour), end: 0).minutesAsleep == 0)
        let parts: [SleepSummary.Part] = [
            .init(.asleep, minutes: 60), .init(.awake, minutes: 5), .init(.asleep, minutes: 30),
        ]
        #expect(SleepSummary(start: 0, end: Timestamp(8 * hour), parts: parts).minutesAsleep == 90)
    }

    @Test func sleepTimeline() throws {
        let sleep = try WireJSON.decode(
            SleepSummary.self,
            from: Data(#"{"start":1000,"end":6000000,"st":[["w",1],["c",2.0],["x",3],["d",0],["r",1]]}"#.utf8))
        // An unknown stage keeps its place. Otherwise the rest of the night would move.
        #expect(
            sleep.timeline == [
                .init(stage: .awake, start: 1_000, end: 61_000), .init(stage: .core, start: 61_000, end: 181_000),
                .init(stage: .asleep, start: 181_000, end: 361_000), .init(stage: .deep, start: 361_000, end: 361_000),
                .init(stage: .rem, start: 361_000, end: 421_000),
            ])
        #expect(SleepSummary(start: 0, end: 1).timeline.isEmpty)
        // Damaged parts do not cost the sums.
        let damaged = try WireJSON.decode(
            SleepSummary.self, from: Data(#"{"start":0,"end":1,"core":9,"st":[["c"]]}"#.utf8))
        #expect(damaged.core == 9 && damaged.parts == nil)
    }

    @Test func ringsWithoutAGoal() {
        #expect(ActivityRings.Progress(5, of: 0).fraction == 0)
        #expect(ActivityRings.Progress(600, of: 400).fraction == 1.5)
    }
}

@Suite struct HealthMergeTests {
    private let everything = Set(HealthItem.allCases)

    @Test func theNewestValueOfEachItemWins() throws {
        var watch = HealthSnapshot()
        watch.heartRate = HealthValue(80, at: 100)
        watch.steps = HealthValue(1_000, at: 100)
        watch.sleep = SleepSummary(start: 0, end: 50, core: 1)
        var phone = HealthSnapshot()
        phone.heartRate = HealthValue(70, at: 90)
        phone.steps = HealthValue(1_200, at: 110)
        phone.noise = HealthValue(55, at: 1)
        phone.sleep = SleepSummary(start: 10, end: 60, core: 2)

        let merged = watch.merged(with: phone, sharing: everything)
        #expect(merged.heartRate?.value == 80)
        #expect(merged.steps?.value == 1_200)
        #expect(merged.noise?.value == 55)
        #expect(merged.sleep?.core == 2)
        #expect(merged.items == [.heartRate, .steps, .noise, .sleep])
        // The order of the sources does not matter.
        #expect(phone.merged(with: watch, sharing: everything) == merged)
        // Merging the same data again changes nothing.
        #expect(merged.merged(with: phone, sharing: everything) == merged)
    }

    @Test func onATieTheOwnValueStays() {
        var mine = HealthSnapshot()
        mine.heartRate = HealthValue(80, at: 100)
        var other = HealthSnapshot()
        other.heartRate = HealthValue(81, at: 100)
        #expect(mine.merged(with: other, sharing: everything).heartRate?.value == 80)
    }

    /// Every switch must remove exactly its own item, on both sides.
    @Test(arguments: HealthItem.allCases)
    func aSwitchThatIsOffRemovesTheItem(_ item: HealthItem) throws {
        var full = HealthSnapshot()
        full.heartRate = HealthValue(1, at: 1)
        full.restingHeartRate = HealthValue(1, at: 1)
        full.heartRateVariability = HeartRateVariability(1, method: .sdnn, at: 1)
        full.bloodOxygen = HealthValue(1, at: 1)
        full.respiratoryRate = HealthValue(1, at: 1)
        full.temperature = HealthValue(1, at: 1)
        full.sleep = SleepSummary(start: 0, end: 1)
        full.steps = HealthValue(1, at: 1)
        full.hourlySteps = HourlySteps(day: try day("2026-12-26"), steps: [1], at: 1)
        full.rings = ActivityRings(move: .init(1, of: 1), exercise: .init(1, of: 1), stand: .init(1, of: 1), at: 1)
        full.noise = HealthValue(1, at: 1)
        full.daylight = HealthValue(1, at: 1)
        #expect(full.items == everything)

        let allowed = everything.subtracting([item])
        #expect(full.merged(with: full, sharing: allowed).items == allowed)
        #expect(HealthSnapshot().merged(with: full, sharing: allowed).items == allowed)
        #expect(full.limited(to: allowed).items == allowed)
        #expect(full.limited(to: [item]).items == [item])
        #expect(full.limited(to: []).isEmpty)
        #expect(full.limited(to: everything) == full)
        // The name of the item must not even appear in what is sent.
        let json = try #require(
            JSONSerialization.jsonObject(with: StateBody.health(full.limited(to: allowed)).plaintext())
                as? [String: Any])
        #expect(json[item.rawValue] == nil)
        if item == .steps { #expect(json["hours"] == nil) }
    }

    @Test func stepsByTheHourFollowTheSwitchOfSteps() throws {
        var health = HealthSnapshot()
        health.hourlySteps = HourlySteps(day: try day("2026-12-26"), steps: [1], at: 5)
        #expect(health.items == [.steps])
        #expect(health.measuredAt(.steps) == 5)
        #expect(health.limited(to: everything.subtracting([.steps])).hourlySteps == nil)
        #expect(health.limited(to: [.steps]).hourlySteps != nil)
    }
}

@Suite struct StateBodyTests {
    @Test func profile() throws {
        let json = #"{"name":"Kiwi","quiet":["23:00","07:30"],"tz":"Asia/Taipei","v":1}"#
        guard case .profile(let profile) = try state(.profile, json) else {
            Issue.record("Not a profile")
            return
        }
        #expect(profile.name == "Kiwi")
        #expect(profile.timeZone?.secondsFromGMT() == 8 * 3_600)
        #expect(try text(.profile(profile)) == json)
        // 2026-12-26 15:30 UTC is 23:30 in this time zone, whatever the zone of this device is.
        let time = Timestamp((Milliseconds(try day("2026-12-26").dayNumber) * 1_440 + 930) * 60_000)
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(profile.isQuiet(at: time, fallback: utc))
        #expect(!profile.isQuiet(at: time + 9 * 3_600_000, fallback: utc))
        // Without a usable zone the fallback counts.
        #expect(!Profile(name: "Kiwi", quietHours: profile.quietHours).isQuiet(at: time, fallback: utc))
        #expect(!Profile(name: "K", quietHours: profile.quietHours, timeZoneName: "Moon/Base").isQuiet(at: time, fallback: utc))
        #expect(!Profile(name: "Kiwi").isQuiet(at: time))
        // It ends at 07:30, which is eight hours later.
        #expect(profile.quietEnd(at: time, fallback: utc) == time + 8 * 3_600_000)
        #expect(profile.quietEnd(at: time + 8 * 3_600_000, fallback: utc) == nil)
        #expect(Profile(name: "Kiwi").quietEnd(at: time) == nil)
    }

    @Test func settings() throws {
        let json = #"{"share":["hr","sleep","steps","alert","location","mindful"],"v":1}"#
        let items: Set<SharingItem> = [
            .steps, .heartRate, .location, .sleep, .alert, SharingItem(rawValue: "mindful"),
        ]
        #expect(try state(.settings, json) == .settings(SharingSettings(items)))
        // A name from a newer version survives.
        #expect(try text(.settings(SharingSettings(items))) == json)
        #expect(SharingSettings(items).healthItems == [.heartRate, .sleep, .steps])
        // Nothing is shared unless it is switched on.
        #expect(try state(.settings, #"{"v":1}"#) == .settings(SharingSettings()))
        #expect(SharingSettings().items.isEmpty)
        #expect(try text(.settings(SharingSettings())) == #"{"share":[],"v":1}"#)
        // Damaged content must not switch anything on.
        #expect(try state(.settings, #"{"share":[5,"cycle"]}"#) == .settings(SharingSettings([.cycle])))
        #expect(throws: (any Error).self) { try state(.settings, #"{"share":"all"}"#) }
    }

    @Test func sharingItems() {
        #expect(SharingItem.all.count == HealthItem.allCases.count + 3)
        #expect(Set(SharingItem.all).count == SharingItem.all.count)
        #expect(Set(SharingItem.all.compactMap(\.healthItem)) == Set(HealthItem.allCases))
        #expect(SharingItem.heartRate.rawValue == "hr" && SharingItem.alert.healthItem == nil)
    }

    /// Every value is limited to what its owner has switched on.
    @Test func whatThePartnerMaySee() throws {
        var health = HealthSnapshot()
        health.heartRate = HealthValue(72, at: 1)
        health.steps = HealthValue(5, at: 1)
        var onlySteps = health
        onlySteps.heartRate = nil
        let steps = SharingSettings([.steps, .location])
        #expect(StateBody.health(health).limited(to: steps) == .health(onlySteps))
        #expect(StateBody.health(health).limited(to: SharingSettings([.sleep])) == nil)
        let location = StateBody.location(SharedLocation(latitude: 1, longitude: 2, accuracy: 3, at: 4))
        #expect(location.limited(to: steps) == location)
        #expect(location.limited(to: SharingSettings([.steps])) == nil)
        let cycle = StateBody.cycle(CycleInfo(periods: []))
        #expect(cycle.limited(to: steps) == nil)
        #expect(cycle.limited(to: SharingSettings([.cycle])) == cycle)
        // These are always visible.
        let mood = StateBody.mood(CurrentMood(mood: .calm, at: 5))
        #expect(mood.limited(to: SharingSettings()) == mood)
    }

    @Test func damagedProfile() throws {
        #expect(try state(.profile, #"{"quiet":["1","2"],"tz":5,"color":3}"#) == .profile(Profile(name: "")))
    }

    @Test func trend() throws {
        let json =
            #"{"days":[{"d":"2026-12-26","hr":74,"hrv":48,"resp":14.5,"rhr":58,"sleep":432,"spo2":97,"#
            + #""steps":6120,"temp":0.2}],"v":1}"#
        guard case .trend(let trend) = try state(.trend, json) else {
            Issue.record("Not a trend")
            return
        }
        let value = try #require(trend.days.first)
        #expect(value.day == (try day("2026-12-26")))
        #expect(value.sleep == 432 && value.heartRate == 74 && value.restingHeartRate == 58)
        #expect(value.heartRateVariability == 48 && value.steps == 6_120 && value.bloodOxygen == 97)
        #expect(value.respiratoryRate == 14.5 && value.temperature == 0.2)
        #expect(try text(.trend(trend)) == json)
    }

    /// Every switch must remove exactly its own item from every day.
    @Test func trendWithoutWhatIsSwitchedOff() throws {
        let first = try day("2026-12-25")
        let days = (0..<2).map { offset in
            var day = HealthTrend.Day(day: first.adding(days: offset))
            day.sleep = 1
            day.heartRate = 2
            day.restingHeartRate = 3
            day.heartRateVariability = 4
            day.bloodOxygen = 5
            day.respiratoryRate = 6
            day.temperature = 7
            day.steps = 8
            return day
        }
        let full = HealthTrend(days: days)
        let everything = full.items
        #expect(everything == Set(HealthItem.allCases).subtracting([.rings, .noise, .daylight]))
        #expect(full.limited(to: everything) == full)
        for item in everything {
            let allowed = everything.subtracting([item])
            let limited = full.limited(to: allowed)
            #expect(limited.items == allowed)
            #expect(limited.days.map(\.day) == days.map(\.day))
            let json = try text(.trend(limited))
            #expect(!json.contains("\"\(item.rawValue)\""))
            #expect(full.limited(to: [item]).items == [item])
        }
        #expect(full.limited(to: []).isEmpty)
        #expect(StateBody.trend(full).limited(to: SharingSettings([.rings, .location])) == nil)
    }

    @Test func trendKeepsTheNewestSevenDays() throws {
        let first = try day("2026-12-20")
        let days = (0..<9).map { HealthTrend.Day(day: first.adding(days: $0)) }
        let trend = HealthTrend(days: days.reversed())
        #expect(trend.days == Array(days.suffix(7)))
        let mixed = try state(.trend, #"{"days":[{"d":"nonsense"},{"d":"2026-12-26","hr":"x","steps":1}]}"#)
        var expected = HealthTrend.Day(day: try day("2026-12-26"))
        expected.steps = 1
        #expect(mixed == .trend(HealthTrend(days: [expected])))
    }

    @Test func location() throws {
        let json = #"{"acc":12,"at":5,"lat":1.5,"lon":-2.25,"v":1}"#
        let location = SharedLocation(latitude: 1.5, longitude: -2.25, accuracy: 12, at: 5)
        #expect(try state(.location, json) == .location(location))
        #expect(try text(.location(location)) == json)
        #expect(location.point == GeoPoint(latitude: 1.5, longitude: -2.25))
    }

    @Test func mood() throws {
        #expect(try state(.mood, #"{"v":1,"m":"calm","at":5}"#) == .mood(CurrentMood(mood: .calm, at: 5)))
        #expect(try text(.mood(CurrentMood(mood: .calm, at: 5))) == #"{"at":5,"m":"calm","v":1}"#)
        guard case .mood(let newer) = try state(.mood, #"{"m":"dreamy","at":5}"#) else {
            Issue.record("Not a mood")
            return
        }
        #expect(!newer.mood.isKnown)
    }

    @Test func cycle() throws {
        let json =
            #"{"last":[{"end":"2026-12-05","start":"2026-12-01"}],"next":{"range":3,"start":"2026-12-29"},"v":1}"#
        let cycle = CycleInfo(
            periods: [.init(start: try day("2026-12-01"), end: try day("2026-12-05"))],
            next: CyclePrediction(start: try day("2026-12-29"), range: 3))
        #expect(try state(.cycle, json) == .cycle(cycle))
        #expect(try text(.cycle(cycle)) == json)
        #expect(
            try state(.cycle, #"{"last":[{"start":"2026-12-01"},{"start":"?"}],"next":null}"#)
                == .cycle(CycleInfo(periods: [.init(start: try day("2026-12-01"))])))
    }

    @Test func shared() throws {
        let json = #"{"dates":[{"date":"2027-02-01","id":"x","name":"Trip","yearly":true}],"since":"2024-05-20","v":1}"#
        let dates = SharedDates(
            since: try day("2024-05-20"),
            dates: [.init(id: "x", name: "Trip", date: try day("2027-02-01"), isYearly: true)])
        #expect(try state(.shared, json) == .shared(dates))
        #expect(try text(.shared(dates)) == json)
        #expect(try state(.shared, "{}") == .shared(SharedDates()))
    }

    @Test func slots() throws {
        for slot in Slot.allCases where slot != .location && slot != .mood && slot != .trend {
            #expect(try state(slot, #"{"v":1,"name":"x"}"#).slot == slot)
        }
        #expect(throws: (any Error).self) { try state(.location, "{}") }
        #expect(throws: (any Error).self) { try state(.health, "nonsense") }
    }
}
