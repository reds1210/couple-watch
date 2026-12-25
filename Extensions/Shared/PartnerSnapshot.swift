import SwiftUI

/// What the widgets and placeholder screens show about the partner.
/// Only sample data exists until the sync code writes real snapshots into the app group.
struct PartnerSnapshot: Equatable, Sendable {
    enum Mood: String, Sendable {
        case calm

        var name: LocalizedStringResource {
            switch self {
            case .calm: .Widgets.moodCalm
            }
        }

        var symbol: String {
            switch self {
            case .calm: "leaf.fill"
            }
        }
    }

    var heartRate: Int
    var heartRateDate: Date
    var mood: Mood
    var lastTouchDate: Date

    static func sample(now: Date = .now) -> PartnerSnapshot {
        PartnerSnapshot(
            heartRate: 72,
            heartRateDate: now.addingTimeInterval(-4 * 60),
            mood: .calm,
            lastTouchDate: now.addingTimeInterval(-37 * 60)
        )
    }
}

extension Date {
    /// Hour and minute, for the measurement time that has to accompany every health number.
    var clockText: String {
        formatted(date: .omitted, time: .shortened)
    }
}
