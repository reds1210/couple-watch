import SwiftUI

/// Drawing operations shared by all dials. Insets, widths and radii are in design units, see `DialGeometry`.
///
/// Gaps around hands are cut out of the drawing instead of being painted in the background colour. That way a dial works on
/// any background, and it stays readable when the system tints a widget to a single colour. The context has to be a layer
/// (`GraphicsContext.drawLayer`), otherwise everything that was drawn before would be cut as well.
struct DialPainter {
    let context: GraphicsContext
    let geometry: DialGeometry

    func ticks(_ angles: [Angle], length: CGFloat, width: CGFloat, color: Color) {
        var path = Path()
        for angle in angles {
            path.move(to: geometry.point(at: angle, inset: 0))
            path.addLine(to: geometry.point(at: angle, inset: length))
        }
        context.stroke(path, with: .color(color), lineWidth: width * geometry.unit)
    }

    func numerals(_ texts: [String]) {
        let fontSize = 10.5 * geometry.unit
        let font = Font.b612(.bold, fixedSize: fontSize)
        for (index, text) in texts.enumerated() {
            let center = geometry.point(at: DialGeometry.angle(ofTurn: Double(index) / Double(texts.count)), inset: 4.5)
            let numeral = context.resolve(Text(verbatim: text).font(font).foregroundStyle(Palette.cream))
            let box = numeral.measure(in: CGSize(width: 1000, height: 1000))
            // Centre the digits, which are 0.75 em high, and not the box of the text, which has more space above them.
            let top = center.y + fontSize * 0.375 - numeral.firstBaseline(in: box)
            context.draw(numeral, at: CGPoint(x: center.x, y: top), anchor: .top)
        }
    }

    /// A line along the radius with round ends, for example a hand or an hour of activity.
    func line(at angle: Angle, from start: CGFloat, to end: CGFloat, width: CGFloat, color: Color, gap: CGFloat = 0) {
        var path = Path()
        path.move(to: geometry.point(at: angle, inset: start))
        path.addLine(to: geometry.point(at: angle, inset: end))
        if gap > 0 { cutOut(path, width: width + gap * 2) }
        context.stroke(path, with: .color(color), style: strokeStyle(width: width, cap: .round))
    }

    func arc(from start: Angle, to end: Angle, inset: CGFloat, width: CGFloat, color: Color, cap: CGLineCap) {
        var path = Path()
        // Core Graphics measures from three o'clock; the angle still grows clockwise because y points down.
        path.addArc(
            center: geometry.center,
            radius: geometry.distance(inset: inset),
            startAngle: start - .degrees(90),
            endAngle: end - .degrees(90),
            clockwise: false
        )
        context.stroke(path, with: .color(color), style: strokeStyle(width: width, cap: cap))
    }

    func dot(at angle: Angle, inset: CGFloat, radius: CGFloat, color: Color) {
        context.fill(circle(at: angle, inset: inset, radius: radius), with: .color(color))
    }

    /// A ring whose outer edge has the given radius.
    func hollowDot(at angle: Angle, inset: CGFloat, radius: CGFloat, lineWidth: CGFloat, color: Color) {
        context.stroke(
            circle(at: angle, inset: inset, radius: radius - lineWidth / 2),
            with: .color(color),
            lineWidth: lineWidth * geometry.unit
        )
    }

    /// A triangle on the edge of the dial that points to the centre. Its outline is cut out again afterwards, half of
    /// that inside the triangle and half outside.
    func pointer(at angle: Angle, tip: CGFloat, base: CGFloat, halfAngle: Angle, color: Color, outline: CGFloat) {
        var path = Path()
        path.move(to: geometry.point(at: angle, inset: tip))
        path.addLine(to: geometry.point(at: angle - halfAngle, inset: base))
        path.addLine(to: geometry.point(at: angle + halfAngle, inset: base))
        path.closeSubpath()
        context.fill(path, with: .color(color))
        cutOut(path, width: outline)
    }

    private func circle(at angle: Angle, inset: CGFloat, radius: CGFloat) -> Path {
        let center = geometry.point(at: angle, inset: inset)
        let length = radius * geometry.unit
        return Path(ellipseIn: CGRect(x: center.x - length, y: center.y - length, width: length * 2, height: length * 2))
    }

    private func cutOut(_ path: Path, width: CGFloat) {
        var eraser = context
        eraser.blendMode = .destinationOut
        eraser.stroke(path, with: .color(.black), style: strokeStyle(width: width, cap: .round))
    }

    private func strokeStyle(width: CGFloat, cap: CGLineCap) -> StrokeStyle {
        StrokeStyle(lineWidth: width * geometry.unit, lineCap: cap, lineJoin: .round)
    }
}
