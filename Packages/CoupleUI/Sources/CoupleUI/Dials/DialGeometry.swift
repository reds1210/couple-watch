import SwiftUI

/// Where things are on a dial. Angles run clockwise from the top. Distances are given the way docs/design.md, section 4,
/// gives them: `inset` is measured from the outer end of the ticks towards the centre, in units of `radius / 79`, so
/// that a drawing looks the same at every size.
public struct DialGeometry: Sendable, Equatable {
    /// `R` on a 42 mm watch, where one unit is one point.
    public static let referenceRadius: CGFloat = 79

    /// Units outside the ticks that belong to the drawing: the partner's hand ends 2 units outside, plus its round end.
    static let overhang: CGFloat = 3.5

    public let center: CGPoint
    /// `R` in the design: distance from the centre to the outer end of the ticks.
    public let radius: CGFloat

    public init(center: CGPoint, radius: CGFloat) {
        self.center = center
        self.radius = radius
    }

    /// The largest dial that fits into a view together with the parts that reach beyond the ticks.
    public init(fitting size: CGSize) {
        self.init(
            center: CGPoint(x: size.width / 2, y: size.height / 2),
            radius: min(size.width, size.height) / 2 * Self.referenceRadius / (Self.referenceRadius + Self.overhang)
        )
    }

    /// Side of the square view in which `init(fitting:)` gives a dial with this radius.
    public static func side(forRadius radius: CGFloat) -> CGFloat {
        radius * 2 * (referenceRadius + overhang) / referenceRadius
    }

    /// `k` in the design: length of one unit in points.
    public var unit: CGFloat { radius / Self.referenceRadius }

    public func distance(inset: CGFloat) -> CGFloat {
        radius - inset * unit
    }

    public func point(at angle: Angle, inset: CGFloat) -> CGPoint {
        let length = distance(inset: inset)
        return CGPoint(
            x: center.x + length * CGFloat(sin(angle.radians)),
            y: center.y - length * CGFloat(cos(angle.radians))
        )
    }

    /// Position of an hour (0 to 24) on a dial that shows a whole day.
    public static func angle(ofHour hour: Double) -> Angle {
        angle(ofTurn: hour / 24)
    }

    /// Position on any dial: 0 is the top, 0.25 the right, 1 the top again.
    public static func angle(ofTurn turn: Double) -> Angle {
        .degrees(turn * 360)
    }
}
