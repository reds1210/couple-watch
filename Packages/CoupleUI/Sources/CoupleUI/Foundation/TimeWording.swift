import Foundation

/// When a value was measured. Every health value has to show this (docs/design.md, sections 1 and 7).
public enum MeasurementTime: Sendable, Hashable {
    case moment(Date)
    /// Known since waking up, such as sleep or resting heart rate.
    case morning(wokeUp: Date)
    /// Measured during the night, such as blood oxygen or breathing rate.
    case night(wokeUp: Date)
}

/// Puts times into words the way docs/design.md, section 7, asks for.
public enum TimeWording {
    public enum Length: Sendable {
        /// "3 分鐘前"
        case full
        /// "3 分", for a narrow table column.
        case compact
    }

    /// - Parameter calendar: Decides what "today" is. Pass the partner's time zone for the partner's day.
    public static func text(
        for time: MeasurementTime,
        now: Date,
        length: Length = .full,
        calendar: Calendar = .current
    ) -> String {
        switch time {
        case .moment(let date):
            return elapsed(since: date, now: now, length: length, calendar: calendar)
        case .morning(let wokeUp) where isThisMorning(wokeUp, now: now, calendar: calendar):
            return L10n.text("今早")
        case .night(let wokeUp) where isThisMorning(wokeUp, now: now, calendar: calendar):
            return L10n.text("昨晚")
        case .morning(let wokeUp), .night(let wokeUp):
            return elapsed(since: wokeUp, now: now, length: length, calendar: calendar)
        }
    }

    /// Counts seconds during the first minute, for values that arrive continuously such as a live heart rate.
    public static func live(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        guard (1..<60).contains(seconds) else {
            return elapsed(since: date, now: now, length: .full, calendar: calendar)
        }
        return L10n.text("\(seconds) 秒前")
    }

    /// "08:52". Always 24 hours, like the dial.
    public static func clock(_ date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return "\(twoDigits(parts.hour ?? 0)):\(twoDigits(parts.minute ?? 0))"
    }

    /// "7:12" for 432 minutes.
    public static func duration(minutes: Int) -> String {
        let total = max(0, minutes)
        return "\(total / 60):\(twoDigits(total % 60))"
    }

    /// False for a nap that ended in the afternoon.
    private static func isThisMorning(_ wokeUp: Date, now: Date, calendar: Calendar) -> Bool {
        wokeUp <= now && calendar.isDate(wokeUp, inSameDayAs: now) && calendar.component(.hour, from: wokeUp) < 12
    }

    private static func elapsed(since date: Date, now: Date, length: Length, calendar: Calendar) -> String {
        let seconds = now.timeIntervalSince(date)
        // A time in the future means that a clock is wrong. Show the date instead of pretending that the value is new.
        guard seconds > -60, seconds < 24 * 3600 else { return day(date, now: now, calendar: calendar) }
        if seconds < 60 { return L10n.text("剛剛") }
        if seconds < 3600 {
            let minutes = Int(seconds / 60)
            return length == .full ? L10n.text("\(minutes) 分鐘前") : L10n.text("\(minutes) 分")
        }
        let hours = Int(seconds / 3600)
        return length == .full ? L10n.text("\(hours) 小時前") : L10n.text("\(hours) 時")
    }

    /// "12/24", with the year if it is not this year.
    private static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let monthAndDay = "\(parts.month ?? 0)/\(parts.day ?? 0)"
        guard let year = parts.year, year != calendar.component(.year, from: now) else { return monthAndDay }
        return "\(year)/\(monthAndDay)"
    }

    private static func twoDigits(_ number: Int) -> String {
        number < 10 ? "0\(number)" : "\(number)"
    }
}
