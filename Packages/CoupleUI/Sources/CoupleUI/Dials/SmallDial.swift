import SwiftUI

/// The dial at the size of a complication or an icon: a few ticks, the partner's sleep and the partner's hand. It has
/// coarser proportions than the full dial, because the full one would turn to dust at this size.
///
/// Without an hour and without sleep it is an empty face, for example behind the icon of a button.
public struct SmallDial: View {
    public enum Ticks: Sendable {
        /// One for every hour, a longer one every six hours.
        case hours
        /// Twelve, a longer one every quarter. For faces with something else on them.
        case sparse

        var scale: DialScale {
            switch self {
            case .hours: DialScale(tickCount: 24, majorEvery: 6)
            case .sparse: DialScale(tickCount: 12, majorEvery: 3)
            }
        }
    }

    /// Hours are in the partner's local time.
    public var partnerHour: Double?
    public var sleep: [HourSpan]
    public var ticks: Ticks
    /// Colour of the round face. `nil` leaves it transparent, which a widget needs when the system tints it.
    public var face: Color?

    public init(partnerHour: Double? = nil, sleep: [HourSpan] = [], ticks: Ticks = .hours, face: Color? = Palette.deep) {
        self.partnerHour = partnerHour
        self.sleep = sleep
        self.ticks = ticks
        self.face = face
    }

    public var body: some View {
        Canvas { context, size in
            let faceRadius = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            if let face {
                let origin = CGPoint(x: center.x - faceRadius, y: center.y - faceRadius)
                let square = CGRect(origin: origin, size: CGSize(width: faceRadius * 2, height: faceRadius * 2))
                context.fill(Path(ellipseIn: square), with: .color(face))
            }
            context.drawLayer { layer in
                let geometry = DialGeometry(center: center, radius: faceRadius * 0.955)
                draw(with: DialPainter(context: layer, geometry: geometry))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func draw(with painter: DialPainter) {
        // Lines never get thinner than what a watch can still show.
        let unit = max(painter.geometry.unit, 0.001)
        let positions = ticks.scale.ticks
        painter.ticks(positions.minor, length: 5.8, width: max(1.3, 0.5 / unit), color: Palette.mist)
        painter.ticks(positions.major, length: 10.8, width: max(2.4, 1 / unit), color: Palette.cream)
        for span in sleep {
            painter.arc(
                from: DialGeometry.angle(ofHour: span.start),
                to: DialGeometry.angle(ofHour: span.start + span.length),
                inset: 24.4, width: 10.6, color: Palette.rest, cap: .round
            )
        }
        if let partnerHour {
            painter.line(
                at: DialGeometry.angle(ofHour: partnerHour), from: 62.5, to: 2.9, width: 7.4, color: Palette.partner, gap: 3
            )
        }
    }
}
