import Foundation

/// When the next period is likely to begin, written `{"start":"2026-12-29","range":3}` on the wire.
public struct CyclePrediction: Codable, Sendable, Hashable {
    /// The most likely first day.
    public var start: CalendarDay
    /// It may just as well begin up to this many days earlier or later.
    public var range: Int

    public init(start: CalendarDay, range: Int) {
        self.start = start
        self.range = max(0, range)
    }

    public var earliest: CalendarDay { start.adding(days: -range) }
    public var latest: CalendarDay { start.adding(days: range) }
}

/// Estimates the next first day from earlier ones. It is a hint for a partner, not medical advice, and not
/// suitable for contraception.
public enum CyclePredictor {
    /// Two starts that are closer than this belong to the same cycle, for example because of spotting.
    static let shortestCycle = 15
    /// Older cycles say little about the next one.
    static let cyclesInUse = 12

    /// Returns nil with too little data: it takes at least two usable cycles, so three first days.
    ///
    /// Cycles that are far from the usual length, for example because an entry is missing, do not count.
    public static func predict(from starts: [CalendarDay]) -> CyclePrediction? {
        var firstDays: [CalendarDay] = []
        for day in starts.sorted() {
            if let last = firstDays.last, day - last < shortestCycle { continue }
            firstDays.append(day)
        }
        let lengths = zip(firstDays.dropFirst(), firstDays).map { $0 - $1 }.suffix(cyclesInUse)
        guard let last = firstDays.last, lengths.count >= 2 else { return nil }

        let middle = median(of: lengths)
        let usable = lengths.map(Double.init).filter { abs($0 - middle) <= max(7, middle / 4) }
        guard usable.count >= 2 else { return nil }

        let count = Double(usable.count)
        let mean = usable.reduce(0, +) / count
        let deviation = (usable.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / (count - 1)).squareRoot()
        // One day is always possible, and a few cycles say less than many.
        let range = min(10, Int((1 + deviation + 2 / count).rounded()))
        return CyclePrediction(start: last.adding(days: Int(mean.rounded())), range: range)
    }

    private static func median(of values: some Collection<Int>) -> Double {
        let sorted = values.sorted()
        let half = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? Double(sorted[half - 1] + sorted[half]) / 2 : Double(sorted[half])
    }
}
