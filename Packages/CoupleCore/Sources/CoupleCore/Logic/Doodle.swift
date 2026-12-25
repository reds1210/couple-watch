import Foundation

/// `doodle`: a small drawing that remembers how it was drawn.
public struct Doodle: Sendable, Hashable {
    /// The raw value is the number on the wire. Unknown numbers are read as `cream`.
    public enum Color: Int, Codable, Sendable, Hashable, CaseIterable {
        case cream = 0
        case red = 1
        case blue = 2
    }

    /// A point of a stroke and the time at which the finger was there.
    public struct Point: Sendable, Hashable {
        /// 0...1000 from left to right.
        public let x: Int
        /// 0...1000 from top to bottom.
        public let y: Int
        /// Milliseconds since the drawing began.
        public let time: Milliseconds

        /// Values outside the canvas are moved to its edge.
        public init(x: Int, y: Int, time: Milliseconds) {
            self.x = min(max(x, 0), 1000)
            self.y = min(max(y, 0), 1000)
            self.time = min(max(time, 0), Doodle.maximumTime)
        }
    }

    /// One line without lifting the finger. A single point is a dot.
    public struct Stroke: Sendable, Hashable {
        public let color: Color
        /// In thousandths of the canvas width.
        public let width: Int
        public let points: [Point]

        /// Times that run backwards are corrected.
        public init(color: Color, width: Int, points: [Point]) {
            self.color = color
            self.width = min(max(width, 1), 1000)
            var latest: Milliseconds = 0
            self.points = points.map { point in
                latest = max(latest, point.time)
                return Point(x: point.x, y: point.y, time: latest)
            }
        }
    }

    static let maximumTime: Milliseconds = 60 * 60_000

    /// Width of the canvas divided by its height, times 1000.
    public let aspectRatio: Int
    /// In the order in which they were drawn. None of them is empty.
    public let strokes: [Stroke]

    public init(aspectRatio: Int, strokes: [Stroke]) {
        self.aspectRatio = min(max(aspectRatio, 100), 10_000)
        self.strokes = strokes.filter { !$0.points.isEmpty }
    }

    public var isEmpty: Bool { strokes.isEmpty }

    /// Milliseconds from the first to the last touch.
    public var duration: Milliseconds { strokes.compactMap { $0.points.last?.time }.max() ?? 0 }
}

extension Doodle: Codable {
    private enum CodingKeys: String, CodingKey {
        case aspectRatio = "ar"
        case strokes = "s"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            aspectRatio: try container.decodeWholeNumber(forKey: .aspectRatio, in: 100...10_000),
            strokes: try container.decode(Readable<Stroke>.self, forKey: .strokes).elements)
    }
}

extension Doodle.Stroke: Codable {
    private enum CodingKeys: String, CodingKey {
        case color = "c"
        case width = "w"
        case points = "p"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let color = try? container.decodeWholeNumber(forKey: .color, in: -1...1000)
        let numbers = try container.decode([WholeNumber].self, forKey: .points).map(\.value)
        let points = stride(from: 0, to: numbers.count - 2, by: 3).map { index in
            Doodle.Point(
                x: Int(min(max(numbers[index], 0), 1000)), y: Int(min(max(numbers[index + 1], 0), 1000)),
                time: numbers[index + 2])
        }
        self.init(
            color: color.flatMap(Doodle.Color.init(rawValue:)) ?? .cream,
            width: try container.decodeWholeNumberIfPresent(forKey: .width, in: 1...1000) ?? 6, points: points)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(color, forKey: .color)
        try container.encode(width, forKey: .width)
        try container.encode(
            points.flatMap { [Milliseconds($0.x), Milliseconds($0.y), $0.time] }, forKey: .points)
    }
}

// MARK: - Recording

/// Turns touches on a canvas into a `Doodle`.
public struct DoodleRecorder: Sendable, Hashable {
    private struct Line: Sendable, Hashable {
        let color: Doodle.Color
        let width: Int
        var points: [Doodle.Point]
    }

    private let width: Double
    private let height: Double
    private var lines: [Line] = []
    private var isDrawing = false
    private var start: Milliseconds?

    /// The size of the canvas, in the unit of the later positions. Returns nil for an empty canvas.
    public init?(width: Double, height: Double) {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        self.width = width
        self.height = height
    }

    /// Puts the finger down. The time may count from anywhere.
    public mutating func begin(
        x: Double, y: Double, color: Doodle.Color, lineWidth: Double, at time: Milliseconds
    ) {
        if start == nil { start = time }
        lines.append(Line(color: color, width: Self.scaled(lineWidth, to: width), points: [point(x, y, time)]))
        isDrawing = true
    }

    /// Moves the finger. While it is not down, this does nothing.
    public mutating func move(x: Double, y: Double, at time: Milliseconds) {
        guard isDrawing else { return }
        lines[lines.count - 1].points.append(point(x, y, time))
    }

    /// Lifts the finger.
    public mutating func end() {
        isDrawing = false
    }

    /// Takes back the last stroke.
    public mutating func undo() {
        _ = lines.popLast()
        isDrawing = false
        if lines.isEmpty { start = nil }
    }

    /// Everything drawn so far. Call `simplified(toFit:)` before sending it.
    public var doodle: Doodle {
        Doodle(
            aspectRatio: Self.scaled(width, to: height),
            strokes: lines.map { Doodle.Stroke(color: $0.color, width: $0.width, points: $0.points) })
    }

    private func point(_ x: Double, _ y: Double, _ time: Milliseconds) -> Doodle.Point {
        Doodle.Point(x: Self.scaled(x, to: width), y: Self.scaled(y, to: height), time: time - (start ?? time))
    }

    /// Thousandths of `whole`.
    private static func scaled(_ value: Double, to whole: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(max(value / whole * 1000, -1), 100_000).rounded())
    }
}

// MARK: - Simplification

extension Doodle {
    /// The same drawing with as few points as possible, small enough for one event.
    ///
    /// The first step removes only what nobody can see: during replay no point is ever off by more than a
    /// thousandth of the canvas width. Only when that is not enough, the tolerance grows. If there are so many
    /// single strokes that even this does not help, the last ones are left out.
    public func simplified(toFit maximumSize: Int = WireLimits.maximumBoxContent) -> Doodle {
        var tolerance = 1.0
        var result = reduced(tolerance)
        while result.size > maximumSize, tolerance < 1000 {
            tolerance *= 1.5
            result = reduced(tolerance)
        }
        while result.size > maximumSize, !result.strokes.isEmpty {
            // Usually right after one or two rounds, because the size is nearly proportional to the strokes.
            let share = Double(maximumSize) / Double(result.size)
            let count = min(result.strokes.count - 1, Int(Double(result.strokes.count) * share))
            result = Doodle(aspectRatio: aspectRatio, strokes: Array(result.strokes.prefix(count)))
        }
        return result
    }

    /// The length of the complete event as JSON. Its time has 13 digits for the next two centuries.
    var size: Int {
        (try? CoupleEvent(at: 9_999_999_999_999, body: .doodle(self)).plaintext().count) ?? .max
    }

    private func reduced(_ tolerance: Double) -> Doodle {
        Doodle(
            aspectRatio: aspectRatio,
            strokes: strokes.map {
                Stroke(color: $0.color, width: $0.width, points: thinned($0.points, tolerance))
            })
    }

    /// Keeps the points without which the replay would be off by more than `tolerance`.
    ///
    /// This is the method of Ramer, Douglas and Peucker, except that it compares positions at the same time
    /// instead of the distance to a line. Speed and pauses are therefore preserved, not only the shape.
    private func thinned(_ points: [Point], _ tolerance: Double) -> [Point] {
        guard points.count > 2 else { return points }
        // A thousandth of the height is longer or shorter than a thousandth of the width.
        let heightScale = 1000 / Double(aspectRatio)
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var ranges = [(0, points.count - 1)]
        while let (first, last) = ranges.popLast() {
            guard last - first > 1 else { continue }
            var worst = (index: first, error: tolerance)
            for index in first + 1..<last {
                let expected = Self.position(at: points[index].time, from: points[first], to: points[last])
                let error = hypot(
                    Double(points[index].x) - expected.x, (Double(points[index].y) - expected.y) * heightScale)
                if error > worst.error { worst = (index, error) }
            }
            guard worst.index != first else { continue }
            keep[worst.index] = true
            ranges.append((first, worst.index))
            ranges.append((worst.index, last))
        }
        return zip(points, keep).filter { $0.1 }.map { $0.0 }
    }

    static func position(at time: Milliseconds, from start: Point, to end: Point) -> (x: Double, y: Double) {
        let length = Double(end.time - start.time)
        let share = length > 0 ? min(max(Double(time - start.time) / length, 0), 1) : 1
        return (
            x: Double(start.x) + Double(end.x - start.x) * share,
            y: Double(start.y) + Double(end.y - start.y) * share
        )
    }
}

// MARK: - Replay

/// Plays a drawing back in the order and the rhythm in which it was made.
public struct DoodleReplay: Sendable, Hashable {
    /// The drawing with the times of the replay.
    public let doodle: Doodle
    /// Milliseconds until everything is visible.
    public let duration: Milliseconds

    /// - Parameters:
    ///   - longestPause: Longer pauses between two strokes are shortened to this.
    ///   - longestDuration: A longer replay is played faster so that it fits.
    public init(_ doodle: Doodle, longestPause: Milliseconds = 400, longestDuration: Milliseconds = 8_000) {
        var skipped: Milliseconds = 0
        var latest: Milliseconds = 0
        var times: [[Milliseconds]] = []
        for stroke in doodle.strokes {
            let begin = stroke.points[0].time
            skipped += max(0, begin - skipped - latest - max(0, longestPause))
            times.append(stroke.points.map { $0.time - skipped })
            latest = max(latest, times.last?.last ?? 0)
        }
        let speed = latest > longestDuration ? Double(max(1, longestDuration)) / Double(latest) : 1
        self.doodle = Doodle(
            aspectRatio: doodle.aspectRatio,
            strokes: zip(doodle.strokes, times).map { stroke, times in
                Doodle.Stroke(
                    color: stroke.color, width: stroke.width,
                    points: zip(stroke.points, times).map { point, time in
                        Doodle.Point(x: point.x, y: point.y, time: Milliseconds((Double(time) * speed).rounded()))
                    })
            })
        duration = self.doodle.duration
    }

    /// What is visible at a moment of the replay. The last line ends where the finger was at that time.
    public func strokes(at elapsed: Milliseconds) -> [Doodle.Stroke] {
        doodle.strokes.compactMap { stroke in
            guard stroke.points[0].time <= elapsed else { return nil }
            var points = Array(stroke.points.prefix { $0.time <= elapsed })
            if let last = points.last, points.count < stroke.points.count {
                let finger = Doodle.position(at: elapsed, from: last, to: stroke.points[points.count])
                points.append(Doodle.Point(x: Int(finger.x.rounded()), y: Int(finger.y.rounded()), time: elapsed))
            }
            return Doodle.Stroke(color: stroke.color, width: stroke.width, points: points)
        }
    }
}
