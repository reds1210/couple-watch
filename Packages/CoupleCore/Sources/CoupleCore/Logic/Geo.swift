import Foundation

/// A place on Earth.
public struct GeoPoint: Sendable, Hashable {
    /// Degrees, -90...90.
    public let latitude: Double
    /// Degrees, -180...180.
    public let longitude: Double

    /// Returns nil when the numbers are not a place on Earth.
    public init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Distance and direction between two people.
public enum Geo {
    private static let earthRadius = 6_371_008.8

    /// The shortest distance over the surface in metres. The error is below 0.6 %.
    public static func distance(from start: GeoPoint, to end: GeoPoint) -> Double {
        let (latitude1, latitude2) = (radians(start.latitude), radians(end.latitude))
        let latitudeStep = sin((latitude2 - latitude1) / 2)
        let longitudeStep = sin(radians(end.longitude - start.longitude) / 2)
        let share = latitudeStep * latitudeStep + cos(latitude1) * cos(latitude2) * longitudeStep * longitudeStep
        return 2 * earthRadius * asin(min(1, share.squareRoot()))
    }

    /// The direction in which the shortest way begins: degrees clockwise from true north, 0..<360.
    public static func bearing(from start: GeoPoint, to end: GeoPoint) -> Double {
        let (latitude1, latitude2) = (radians(start.latitude), radians(end.latitude))
        let longitudeStep = radians(end.longitude - start.longitude)
        let east = sin(longitudeStep) * cos(latitude2)
        let north = cos(latitude1) * sin(latitude2) - sin(latitude1) * cos(latitude2) * cos(longitudeStep)
        return normalized(atan2(east, north) * 180 / .pi)
    }

    /// Where an arrow on the screen has to point: degrees clockwise from the top edge, -180..<180.
    ///
    /// - Parameter heading: The direction of the top edge in degrees from true north (`CLHeading.trueHeading`).
    public static func arrowAngle(bearing: Double, heading: Double) -> Double {
        let angle = normalized(bearing - heading)
        return angle >= 180 ? angle - 360 : angle
    }

    /// The same direction as `angle`, written so that turning there from `current` takes the short way.
    /// Use it for animations: a turn from 350° to 10° becomes 350° to 370°.
    public static func shortestTurn(from current: Double, to angle: Double) -> Double {
        current + arrowAngle(bearing: angle, heading: current)
    }

    private static func normalized(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0 }
        let rest = degrees.truncatingRemainder(dividingBy: 360)
        // A tiny negative rest would become exactly 360.
        let positive = rest < 0 ? rest + 360 : rest
        return positive >= 360 ? 0 : positive
    }

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
}

/// A distance that is no more precise than the positions behind it.
public enum RoundedDistance: Sendable, Hashable {
    /// The positions cannot tell the two people apart. They are at most this far from each other.
    /// 50 and less may be called "together".
    case within(meters: Int)
    /// A multiple of 10, below 1000.
    case meters(Int)
    /// One decimal below 10 km, a whole number above.
    case kilometers(Double)

    /// - Parameters:
    ///   - meters: The measured distance.
    ///   - uncertainty: The sum of the accuracy radii of both positions in metres.
    public init(_ meters: Double, uncertainty: Double = 0) {
        let distance = meters.isFinite ? max(0, meters) : 0
        let doubt = uncertainty.isFinite ? max(10, uncertainty) : 10
        if distance <= doubt {
            self = .within(meters: Self.nextRoundNumber(doubt))
        } else if distance < 995 {
            self = .meters(Int((distance / 10).rounded()) * 10)
        } else if distance < 9_950 {
            self = .kilometers((distance / 100).rounded() / 10)
        } else {
            self = .kilometers((distance / 1_000).rounded())
        }
    }

    /// 50, 100, 200, 500, 1000 and so on, up to half the way around the Earth.
    private static func nextRoundNumber(_ meters: Double) -> Int {
        var scale = 10
        while scale < 100_000_000 {
            for factor in [1, 2, 5] where scale * factor >= 50 && Double(scale * factor) >= meters {
                return min(scale * factor, 20_000_000)
            }
            scale *= 10
        }
        return 20_000_000
    }
}
