import SwiftUI

/// Content of a `RingDial`. Positions are turns: 0 is the top, 0.25 the right, 1 the top again. Insets, widths and radii
/// are in the units of `DialGeometry`: 79 units from the outer end of the ticks to the centre.
public struct RingDialModel: Sendable, Equatable {
    /// Part of a ring, clockwise.
    public struct Arc: Sendable, Equatable {
        public var start: Double
        public var end: Double
        public var inset: CGFloat
        public var width: CGFloat
        public var color: Color
        public var isRounded: Bool

        public init(from start: Double, to end: Double, inset: CGFloat, width: CGFloat, color: Color, isRounded: Bool = true) {
            self.start = start
            self.end = end
            self.inset = inset
            self.width = width
            self.color = color
            self.isRounded = isRounded
        }
    }

    /// A short line along the radius whose length stands for a value.
    public struct Bar: Sendable, Equatable {
        public var position: Double
        public var startInset: CGFloat
        public var endInset: CGFloat
        public var width: CGFloat
        public var color: Color

        public init(at position: Double, from startInset: CGFloat, to endInset: CGFloat, width: CGFloat, color: Color) {
            self.position = position
            self.startInset = startInset
            self.endInset = endInset
            self.width = width
            self.color = color
        }
    }

    public struct Dot: Sendable, Equatable {
        public var position: Double
        public var inset: CGFloat
        public var radius: CGFloat
        public var color: Color

        public init(at position: Double, inset: CGFloat, radius: CGFloat, color: Color) {
            self.position = position
            self.inset = inset
            self.radius = radius
            self.color = color
        }
    }

    public struct Hand: Sendable, Equatable {
        public var position: Double
        public var startInset: CGFloat
        public var endInset: CGFloat
        public var width: CGFloat
        public var color: Color
        /// Space that is kept free on both sides of the hand.
        public var gap: CGFloat

        public init(
            at position: Double, from startInset: CGFloat, to endInset: CGFloat = 0, width: CGFloat, color: Color, gap: CGFloat = 0
        ) {
            self.position = position
            self.startInset = startInset
            self.endInset = endInset
            self.width = width
            self.color = color
            self.gap = gap
        }
    }

    /// `nil` draws neither ticks nor numbers.
    public var scale: DialScale?
    public var arcs: [Arc]
    public var bars: [Bar]
    public var dots: [Dot]
    public var hands: [Hand]

    public init(scale: DialScale? = nil, arcs: [Arc] = [], bars: [Bar] = [], dots: [Dot] = [], hands: [Hand] = []) {
        self.scale = scale
        self.arcs = arcs
        self.bars = bars
        self.dots = dots
        self.hands = hands
    }
}

/// A dial for anything that goes round once: six seconds of touches, half a minute of voice, a night. `RingDialModel` has
/// a factory for each of these. It fills the largest square it gets; use `DialGeometry.side(forRadius:)` for an exact
/// radius and `overlay` for the texts in the middle.
///
/// The dial is hidden from VoiceOver. The screen that shows it has to describe it.
public struct RingDial: View {
    public var model: RingDialModel

    public init(_ model: RingDialModel) {
        self.model = model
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
        if let scale = model.scale {
            let ticks = scale.ticks
            painter.ticks(ticks.minor, length: 3.5, width: 0.8, color: Palette.mist)
            painter.ticks(ticks.major, length: 6.5, width: 1.5, color: Palette.cream)
            painter.numerals(scale.numerals)
        }
        for arc in model.arcs where arc.end > arc.start {
            painter.arc(
                from: DialGeometry.angle(ofTurn: arc.start), to: DialGeometry.angle(ofTurn: arc.end),
                inset: arc.inset, width: arc.width, color: arc.color, cap: arc.isRounded ? .round : .butt
            )
        }
        for bar in model.bars {
            painter.line(
                at: DialGeometry.angle(ofTurn: bar.position), from: bar.startInset, to: bar.endInset,
                width: bar.width, color: bar.color
            )
        }
        for dot in model.dots {
            painter.dot(at: DialGeometry.angle(ofTurn: dot.position), inset: dot.inset, radius: dot.radius, color: dot.color)
        }
        for hand in model.hands {
            painter.line(
                at: DialGeometry.angle(ofTurn: hand.position), from: hand.startInset, to: hand.endInset,
                width: hand.width, color: hand.color, gap: hand.gap
            )
        }
    }
}
