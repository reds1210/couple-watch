import Foundation

/// A length of time in milliseconds.
///
/// Always 64 bits: `Int` has only 32 bits on Apple Watch models with the arm64_32 architecture,
/// which is too small for a Unix time in milliseconds.
public typealias Milliseconds = Int64

/// A point in time as Unix milliseconds, the only time format on the wire.
public struct Timestamp: Sendable, Hashable, Comparable {
    /// Milliseconds since 1970-01-01 00:00 UTC.
    public let milliseconds: Milliseconds

    /// The range JavaScript dates allow. Keeping inside it means that subtracting two times never overflows.
    private static let limit: Milliseconds = 8_640_000_000_000_000

    /// Values outside the range of JavaScript dates are moved to its edge.
    public init(_ milliseconds: Milliseconds) {
        self.milliseconds = min(max(milliseconds, -Self.limit), Self.limit)
    }

    public init(_ date: Date) {
        let value = (date.timeIntervalSince1970 * 1000).rounded()
        let limit = Double(Self.limit)
        self.init(value.isNaN ? 0 : Milliseconds(min(max(value, -limit), limit)))
    }

    public var date: Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    public static func < (left: Timestamp, right: Timestamp) -> Bool {
        left.milliseconds < right.milliseconds
    }

    public static func + (time: Timestamp, span: Milliseconds) -> Timestamp {
        let (sum, overflow) = time.milliseconds.addingReportingOverflow(span)
        return Timestamp(overflow ? (span > 0 ? .max : .min) : sum)
    }

    public static func - (time: Timestamp, span: Milliseconds) -> Timestamp {
        let (difference, overflow) = time.milliseconds.subtractingReportingOverflow(span)
        return Timestamp(overflow ? (span > 0 ? .min : .max) : difference)
    }

    /// The time from `right` to `left`, negative when `left` is earlier.
    public static func - (left: Timestamp, right: Timestamp) -> Milliseconds {
        left.milliseconds - right.milliseconds
    }
}

extension Timestamp: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int64) {
        self.init(value)
    }
}

extension Timestamp: Codable {
    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decodeWholeNumber())
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(milliseconds)
    }
}

extension Duration {
    /// Rounded towards zero, and kept inside the range of `Milliseconds`.
    var wholeMilliseconds: Milliseconds {
        let (seconds, attoseconds) = components
        let limit = Milliseconds.max / 1000 - 1
        return min(max(seconds, -limit), limit) * 1000 + attoseconds / 1_000_000_000_000_000
    }
}
