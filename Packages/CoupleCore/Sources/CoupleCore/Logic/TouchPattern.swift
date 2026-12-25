import Foundation

/// A tapped rhythm that always keeps to the limits of the protocol, whatever it was made from.
///
/// This also protects the receiver: the watch cannot play taps that are less than 100 ms apart.
public struct TouchPattern: Sendable, Hashable {
    public static let maximumTaps = 24
    public static let maximumLength: Milliseconds = 6_000
    public static let minimumGap: Milliseconds = 100

    /// Milliseconds since the first tap. The first value is 0, the values rise, and there is at least one.
    public let offsets: [Milliseconds]

    /// Accepts tap times in any order and with any origin. Returns nil without a single tap.
    ///
    /// A tap that comes too soon after the one before is moved back until the gap is long enough. It does not
    /// disappear, because every tap was meant. Later taps keep their own time as far as possible. What does not
    /// fit into the number of taps or the length is left out.
    public init?(taps: [Milliseconds]) {
        let sorted = taps.sorted()
        guard let first = sorted.first else { return nil }
        var offsets: [Milliseconds] = []
        for tap in sorted {
            // Two times from a stranger may be further apart than a 64-bit number can say.
            let (distance, overflow) = tap.subtractingReportingOverflow(first)
            let earliest = offsets.last.map { $0 + Self.minimumGap } ?? 0
            let offset = max(overflow ? .max : distance, earliest)
            guard offset <= Self.maximumLength, offsets.count < Self.maximumTaps else { break }
            offsets.append(offset)
        }
        self.offsets = offsets
    }

    /// One short tap.
    public static let single = TouchPattern(offsets: [0])

    private init(offsets: [Milliseconds]) {
        self.offsets = offsets
    }

    /// The time from the first to the last tap.
    public var length: Milliseconds { offsets.last ?? 0 }

    /// How long to wait before each tap when they are played one after the other. The first value is 0.
    public var gaps: [Milliseconds] {
        zip(offsets, [0] + offsets).map { $0 - $1 }
    }

    /// When to play each tap, seen from now.
    ///
    /// - Parameter lead: A pause before the first tap, for example for an announcement or an animation.
    public func playbackOffsets(after lead: Duration = .zero) -> [Duration] {
        offsets.map { lead + .milliseconds($0) }
    }
}

extension TouchPattern: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let pattern = TouchPattern(taps: try container.decode([WholeNumber].self).map(\.value)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "A touch needs at least one tap")
        }
        self = pattern
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(offsets)
    }
}

/// Collects taps while the finger is at work.
public struct TouchRecorder: Sendable, Hashable {
    private var taps: [Milliseconds] = []

    public init() {}

    /// Adds a tap. The time may count from anywhere, for example from the start of the device.
    /// Returns false when the pattern is full and the tap was not taken.
    @discardableResult
    public mutating func tap(at time: Milliseconds) -> Bool {
        guard !isFull(at: time) else { return false }
        taps.append(time)
        return true
    }

    public var count: Int { taps.count }

    /// True when a tap at this time would no longer be part of the pattern: send it now.
    public func isFull(at time: Milliseconds) -> Bool {
        guard let first = taps.first, let pattern else { return false }
        let next = max(time - first, pattern.length + TouchPattern.minimumGap)
        return taps.count >= TouchPattern.maximumTaps || next > TouchPattern.maximumLength
    }

    /// What was tapped so far. nil before the first tap.
    public var pattern: TouchPattern? { TouchPattern(taps: taps) }

    public mutating func reset() {
        taps = []
    }
}
