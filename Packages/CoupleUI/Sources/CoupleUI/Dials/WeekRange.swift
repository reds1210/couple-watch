import SwiftUI

/// The lowest and highest value of the last seven days together with the current one.
public struct WeekRange: Sendable, Equatable {
    public var low: Double
    public var high: Double
    public var current: Double

    public init(low: Double, high: Double, current: Double) {
        self.low = low
        self.high = high
        self.current = current
    }

    /// Where the current value lies: 0 is the lowest, 1 the highest. A new extreme stays at the end of the line.
    public var position: Double {
        guard high > low else { return 0.5 }
        return min(max((current - low) / (high - low), 0), 1)
    }
}

/// The week as a line, today as a red dot. Hidden from VoiceOver, because the number next to it says more.
public struct WeekRangeBar: View {
    public var range: WeekRange

    public init(_ range: WeekRange) {
        self.range = range
    }

    public var body: some View {
        Canvas { context, size in
            let line = CGRect(x: 0, y: size.height / 2 - 1, width: size.width, height: 2)
            let dot = CGPoint(x: 3 + (size.width - 6) * CGFloat(range.position), y: size.height / 2)
            context.drawLayer { layer in
                layer.fill(Path(roundedRect: line, cornerRadius: 1), with: .color(Palette.mist))
                // Cut out instead of painted, so that the gap works on every background and in one colour.
                layer.blendMode = .destinationOut
                layer.fill(circle(at: dot, radius: 5), with: .color(.black))
                layer.blendMode = .normal
                layer.fill(circle(at: dot, radius: 3), with: .color(Palette.partner))
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    private func circle(at center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}

/// One health value of the partner. The model cannot be made without the time of the measurement.
public struct WeekRangeRowModel: Sendable, Equatable, Identifiable {
    public var name: String
    /// `nil` when there are not enough days to compare with.
    public var range: WeekRange?
    /// Ready to show, for example "6,120" or "97%".
    public var value: String
    public var time: MeasurementTime

    public var id: String { name }

    public init(name: String, range: WeekRange?, value: String, time: MeasurementTime) {
        self.name = name
        self.range = range
        self.value = value
        self.time = time
    }

    func accessibilityLabel(now: Date, calendar: Calendar) -> String {
        L10n.measurement(name, value: value, time: TimeWording.text(for: time, now: now, calendar: calendar))
    }
}

/// Table row: name, week, value, time. The columns of all rows line up, and each row can be the label of a button.
/// Together with a `Hairline` above it, it has the row height of the design.
public struct WeekRangeRow: View {
    @Environment(\.screenMetrics) private var metrics
    /// Grows with the text size, because the columns have to make room for the text.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    public var model: WeekRangeRowModel
    public var now: Date
    public var calendar: Calendar

    /// - Parameter calendar: Decides what "this morning" is; pass the partner's time zone.
    public init(_ model: WeekRangeRowModel, now: Date, calendar: Calendar = .current) {
        self.model = model
        self.now = now
        self.calendar = calendar
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            row(showsRange: true)
            // Large text: the line goes first, the number and its time always stay.
            row(showsRange: false)
        }
        .frame(minHeight: metrics.value(24, 26))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: model.accessibilityLabel(now: now, calendar: calendar)))
    }

    private func row(showsRange: Bool) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: model.name)
                .typeStyle(.label)
                .frame(minWidth: metrics.value(24, 26) * textScale, alignment: .leading)
            Group {
                if showsRange, let range = model.range {
                    WeekRangeBar(range)
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(minWidth: showsRange ? 24 : 0, maxWidth: .infinity)
            .padding(.leading, metrics.value(9, 11))
            .padding(.trailing, metrics.value(8, 9.5))
            Text(verbatim: model.value)
                .typeStyle(.tableValue)
                .frame(minWidth: metrics.value(46.5, 48) * textScale, alignment: .trailing)
            Text(verbatim: TimeWording.text(for: model.time, now: now, length: .compact, calendar: calendar))
                .typeStyle(.footnote)
                .foregroundStyle(Palette.mist)
                .frame(minWidth: metrics.value(36.5, 38.5) * textScale, alignment: .trailing)
        }
        .lineLimit(1)
    }
}
