import SwiftUI

/// The ticks around a dial and the numbers between them.
public struct DialScale: Sendable, Equatable {
    /// Number of ticks on a full turn, including those that are left out next to a number.
    public var tickCount: Int
    /// Every n-th tick is long and cream. `nil` makes all of them short.
    public var majorEvery: Int?
    /// Texts spread evenly around the dial, clockwise from the top.
    public var numerals: [String]

    public init(tickCount: Int, majorEvery: Int? = nil, numerals: [String] = []) {
        self.tickCount = tickCount
        self.majorEvery = majorEvery
        self.numerals = numerals
    }

    /// 24 hours with a tick every 15 minutes.
    public static let day = DialScale(tickCount: 96, majorEvery: 4, numerals: ["0", "6", "12", "18"])

    /// No tick is drawn closer to the middle of a number than this.
    static let numeralClearance = 5.0

    struct Ticks: Equatable {
        var minor: [Angle] = []
        var major: [Angle] = []
    }

    var ticks: Ticks {
        var result = Ticks()
        for index in 0..<max(tickCount, 0) where !isNextToNumeral(tick: index) {
            let angle = DialGeometry.angle(ofTurn: Double(index) / Double(tickCount))
            if let majorEvery, index.isMultiple(of: majorEvery) {
                result.major.append(angle)
            } else {
                result.minor.append(angle)
            }
        }
        return result
    }

    private func isNextToNumeral(tick: Int) -> Bool {
        guard !numerals.isEmpty else { return false }
        let spacing = 360 / Double(numerals.count)
        let degrees = 360 * Double(tick) / Double(tickCount)
        let pastNumeral = degrees.truncatingRemainder(dividingBy: spacing)
        return min(pastNumeral, spacing - pastNumeral) < Self.numeralClearance + 0.001
    }
}
