import SwiftUI

/// The 24-hour dial of the partner's day (docs/design.md, section 4). It fills the largest square it gets; use
/// `DialGeometry.side(forRadius:)` for an exact radius and `overlay` for the texts in the middle.
///
/// The dial is hidden from VoiceOver. The screen that shows it has to describe it in one sentence.
public struct DayDial: View, Animatable {
    public struct Layers: OptionSet, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let quarterTicks = Layers(rawValue: 1 << 0)
        public static let hourTicks = Layers(rawValue: 1 << 1)
        public static let numerals = Layers(rawValue: 1 << 2)
        public static let sleep = Layers(rawValue: 1 << 3)
        public static let activity = Layers(rawValue: 1 << 4)
        public static let marks = Layers(rawValue: 1 << 5)
        public static let myTime = Layers(rawValue: 1 << 6)
        public static let partnerHand = Layers(rawValue: 1 << 7)

        public static let all: Layers = [
            .quarterTicks, .hourTicks, .numerals, .sleep, .activity, .marks, .myTime, .partnerHand,
        ]
    }

    public var model: DayDialModel
    public var layers: Layers

    public init(_ model: DayDialModel, layers: Layers = .all) {
        self.model = model
        self.layers = layers
    }

    /// Lets the hand and the triangle move along the edge. A full turn is an increase of 24 hours.
    nonisolated public var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(model.partnerHour ?? 0, model.myHour ?? 0) }
        set {
            if model.partnerHour != nil { model.partnerHour = newValue.first }
            if model.myHour != nil { model.myHour = newValue.second }
        }
    }

    public var body: some View {
        Canvas { context, size in
            let geometry = DialGeometry(fitting: size)
            context.drawLayer { layer in
                draw(with: DialPainter(context: layer, geometry: geometry))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func draw(with painter: DialPainter) {
        let scale = DialScale.day
        let ticks = scale.ticks
        if layers.contains(.quarterTicks) {
            painter.ticks(ticks.minor, length: 3.5, width: 0.8, color: Palette.mist)
        }
        if layers.contains(.hourTicks) {
            painter.ticks(ticks.major, length: 6.5, width: 1.5, color: Palette.cream)
        }
        if layers.contains(.numerals) {
            painter.numerals(scale.numerals)
        }
        if layers.contains(.sleep) {
            for span in model.sleep {
                painter.arc(
                    from: DialGeometry.angle(ofHour: span.start),
                    to: DialGeometry.angle(ofHour: span.start + span.length),
                    inset: 16, width: 6.5, color: Palette.rest, cap: .round
                )
            }
        }
        if layers.contains(.activity) {
            for (hour, level) in model.activity.enumerated() where level > 0 {
                painter.line(
                    at: DialGeometry.angle(ofHour: Double(hour) + 0.5),
                    from: 21, to: 21 - 10.5 * CGFloat(level), width: 4, color: Palette.cream
                )
            }
        }
        if layers.contains(.marks) {
            for mark in model.marks {
                let angle = DialGeometry.angle(ofHour: mark.hour)
                switch mark.direction {
                case .received:
                    painter.dot(at: angle, inset: 28.5, radius: 3, color: Palette.partner)
                case .sent:
                    painter.hollowDot(at: angle, inset: 28.5, radius: 3, lineWidth: 1.5, color: Palette.cream)
                }
            }
        }
        if layers.contains(.myTime), let hour = model.myHour {
            painter.pointer(
                at: DialGeometry.angle(ofHour: hour), tip: 7.5, base: -2.5, halfAngle: .degrees(3.6),
                color: Palette.cream, outline: 1.5
            )
        }
        if layers.contains(.partnerHand), let hour = model.partnerHour {
            painter.line(
                at: DialGeometry.angle(ofHour: hour), from: 29, to: -2, width: 3, color: Palette.partner, gap: 1.5
            )
        }
    }
}
