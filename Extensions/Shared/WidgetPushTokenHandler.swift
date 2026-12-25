import CoupleKit
import WidgetKit

/// Receives the push token for widget updates. For now it is only kept in the app group, where the app can show it.
struct WidgetPushTokenHandler: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        PushTokenStore.save(pushInfo.token, for: .widgets)
    }
}
