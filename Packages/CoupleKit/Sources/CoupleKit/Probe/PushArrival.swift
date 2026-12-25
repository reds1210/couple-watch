import Foundation

/// The part of a push that the probe logs when it arrives.
public struct PushArrival: Equatable, Sendable {
    public let eventID: String?

    /// Server time in Unix milliseconds, `e.at` in the payload. `docs/protocol.md` does not define this field yet;
    /// without it only the arrival time is logged.
    public let sentAt: Date?

    public init(userInfo: [AnyHashable: Any]) {
        let event = userInfo["e"] as? [String: Any]
        eventID = event?["id"] as? String
        sentAt = (event?["at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
    }

    /// `place` says which part of the system received the push.
    public func log(at place: String, date: Date = .now, to log: ProbeLog = .shared) {
        var line = "arrived at=\(place) id=\(eventID ?? "-")"
        if let sentAt {
            line += " delay=\(date.timeIntervalSince(sentAt).formatted(Self.delayStyle))"
        }
        log.write(.push, line, at: date)
    }

    private static let delayStyle = FloatingPointFormatStyle<Double>(locale: Locale(identifier: "en_US_POSIX"))
        .precision(.fractionLength(3))
        .grouping(.never)
}
