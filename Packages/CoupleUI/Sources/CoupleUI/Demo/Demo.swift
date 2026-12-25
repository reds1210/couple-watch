import Foundation

/// Sample values of the design pictures, for previews, demo screens and CI. All names and numbers are invented.
public enum Demo {
    /// 26 December 2026, 22:09 for me and 23:09 for the partner.
    public static let now = Date(timeIntervalSince1970: 1_798_294_140)
    public static let myTimeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .gmt
    public static let partnerTimeZone = TimeZone(secondsFromGMT: 9 * 3600) ?? .gmt

    /// The partner's day decides what "this morning" means.
    public static let partnerCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = partnerTimeZone
        return calendar
    }()

    public static let partnerName = "小滿"
    public static let mood = L10n.text("平靜")
    public static let heartRate = 72
    public static let heartRateTime = MeasurementTime.moment(now.addingTimeInterval(-3 * 60))
    public static let sleepMinutes = 432

    public static let sleep = HourSpan(start: 0.17, end: 7.4)

    public static let dayDial = DayDialModel(
        partnerHour: DayDialModel.hour(of: now, in: partnerTimeZone),
        myHour: DayDialModel.hour(of: now, in: myTimeZone),
        sleep: [sleep],
        hourlySteps: [0, 0, 0, 0, 0, 0, 0, 301, 803, 301, 150, 251, 702, 351, 100, 201, 301, 451, 953, 602, 251, 301, 101, 0],
        marks: [
            .init(hour: 8.1, direction: .received),
            .init(hour: 12.55, direction: .received),
            .init(hour: 18.8, direction: .sent),
            .init(hour: 21.4, direction: .received),
            .init(hour: 22.69, direction: .sent),
        ]
    )

    public static let weekRows: [WeekRangeRowModel] = {
        let wokeUp = now.addingTimeInterval(-(15 * 60 + 45) * 60)
        return [
            WeekRangeRowModel(
                name: L10n.text("心率"), range: WeekRange(low: 62, high: 86, current: 72), value: "72", time: heartRateTime
            ),
            WeekRangeRowModel(
                name: L10n.text("步數"), range: WeekRange(low: 2150, high: 9350, current: 6120), value: "6,120",
                time: .moment(now.addingTimeInterval(-12 * 60))
            ),
            WeekRangeRowModel(
                name: L10n.text("變異"), range: WeekRange(low: 31, high: 55, current: 48), value: "48",
                time: .moment(now.addingTimeInterval(-2 * 3600))
            ),
            WeekRangeRowModel(
                name: L10n.text("睡眠"), range: WeekRange(low: 320, high: 457, current: 432),
                value: TimeWording.duration(minutes: sleepMinutes), time: .morning(wokeUp: wokeUp)
            ),
            WeekRangeRowModel(
                name: L10n.text("靜止"), range: WeekRange(low: 56, high: 63, current: 58), value: "58",
                time: .morning(wokeUp: wokeUp)
            ),
            WeekRangeRowModel(
                name: L10n.text("血氧"), range: WeekRange(low: 95, high: 98.3, current: 97), value: "97%",
                time: .night(wokeUp: wokeUp)
            ),
            WeekRangeRowModel(
                name: L10n.text("呼吸"), range: WeekRange(low: 13.6, high: 15.4, current: 14.5), value: "14.5",
                time: .night(wokeUp: wokeUp)
            ),
        ]
    }()

    /// Seconds since the first of five taps.
    public static let rhythmTaps: [TimeInterval] = [0, 0.4, 0.8, 1.7, 2.25]
    public static let rhythmElapsed: TimeInterval = 2.7

    /// Loudness every half second.
    public static let voiceLevels: [Double] = [
        0.69, 1.00, 0.60, 0.30, 0.56, 0.54, 0.09, 0.16, 0.69, 0.70, 0.42, 0.68, 0.95,
        0.52, 0.15, 0.41, 0.53, 0.17, 0.25, 0.80, 0.84, 0.47, 0.58, 0.83, 0.43,
    ]

    public static let holdingSeconds: TimeInterval = 42

    /// Heart rate every five minutes since 19:33.
    public static let dateStart = 19.55
    public static let dateHeartRates: [Double] = [
        72, 70, 83, 95, 93, 85, 83, 93, 98, 89, 75, 71, 79, 87, 82, 73,
        77, 91, 100, 94, 118, 83, 90, 92, 81, 69, 70, 83, 89, 84, 78, 84,
    ]

    public static let nightStart = 0.17
    public static let night: [RingDialModel.SleepPeriod] = [
        .init(.core, minutes: 35), .init(.deep, minutes: 41), .init(.core, minutes: 38), .init(.rem, minutes: 20),
        .init(.core, minutes: 43), .init(.deep, minutes: 23), .init(.core, minutes: 34), .init(.rem, minutes: 32),
        .init(.awake, minutes: 10), .init(.core, minutes: 58), .init(.rem, minutes: 34), .init(.core, minutes: 50),
        .init(.rem, minutes: 24),
    ]
}
