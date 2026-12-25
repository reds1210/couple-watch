#if os(macOS)
import CoupleUI
import SwiftUI

/// One picture to render.
@MainActor
struct Snapshot {
    let name: String
    let size: CGSize
    let scale: CGFloat
    /// File in docs/design with the same size.
    let reference: String?
    let content: AnyView

    func render() throws -> CGImage {
        let renderer = ImageRenderer(content: content.frame(width: size.width, height: size.height))
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = scale
        guard let image = renderer.cgImage else { throw SnapshotError.notRendered(name) }
        return image
    }

    /// A full watch screen with the rounded corners of the display and the clock that the system draws.
    static func watch(_ name: String, _ metrics: ScreenMetrics, reference: String? = nil, content: some View) -> Snapshot {
        Snapshot(
            name: name, size: metrics.size, scale: 2, reference: reference,
            content: AnyView(WatchDisplay(metrics: metrics) { content })
        )
    }
}

/// What is around a watch app: the shape of the display and the system clock.
private struct WatchDisplay<Content: View>: View {
    let metrics: ScreenMetrics
    @ViewBuilder let content: Content

    var body: some View {
        content
            .overlay(alignment: .topTrailing) {
                Text(verbatim: TimeWording.clock(Demo.now, in: Demo.myTimeZone))
                    .font(.b612(.bold, fixedSize: 16))
                    .foregroundStyle(.white)
                    .frame(height: metrics.watchClockCenter * 2 + 1)
                    .padding(.trailing, metrics.value(20.5, 23.5))
            }
            .clipShape(RoundedRectangle(cornerRadius: metrics.value(50, 56), style: .continuous))
            .background(.black)
    }
}
#endif
