import AppIntents
import CoupleKit
import Foundation
import WidgetKit

/// Runs from the Smart Stack button, the iPhone widget and the Control Center control without opening the app.
/// Placeholder: it only remembers the tap, nothing is sent yet.
struct SendTouchIntent: AppIntent {
    static let title = LocalizedStringResource("touchIntentTitle", table: "Widgets")
    static let description = IntentDescription(LocalizedStringResource("touchIntentDescription", table: "Widgets"))

    func perform() async throws -> some IntentResult {
        TouchHistory.recordTouch(at: .now)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.touch)
        return .result()
    }
}

/// Time of the last touch sent from a widget, kept in the app group.
enum TouchHistory {
    private static let key = "lastSentTouch"

    static var lastTouch: Date? {
        defaults?.object(forKey: key) as? Date
    }

    static func recordTouch(at date: Date) {
        defaults?.set(date, forKey: key)
    }

    private static var defaults: UserDefaults? {
        AppIdentifiers.appGroup.flatMap(UserDefaults.init(suiteName:))
    }
}
