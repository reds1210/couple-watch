import SwiftUI

/// The square on which every large dial is drawn.
///
/// Dials are hidden from VoiceOver. The screen that shows one has to describe it in words.
struct DialCanvas: View {
    /// Distance from the centre to the outer end of the ticks. `nil` fills the space that is offered.
    var radius: CGFloat?
    var draw: (DialPainter) -> Void

    var body: some View {
        Canvas { context, size in
            // Gaps are cut out of a layer of their own, so that they do not cut the background as well.
            context.drawLayer { layer in
                draw(DialPainter(context: layer, geometry: geometry(in: size)))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func geometry(in size: CGSize) -> DialGeometry {
        guard let radius else { return DialGeometry(fitting: size) }
        return DialGeometry(center: CGPoint(x: size.width / 2, y: size.height / 2), radius: radius)
    }

    /// Whole points, because a canvas that starts between two pixels gets moved or blurred.
    private var side: CGFloat? {
        radius.map { DialGeometry.side(forRadius: $0).rounded(.up) }
    }
}
