import SwiftUI
import WidgetKit

/// Control Center, Lock Screen and Action button on the iPhone, Control Center and Action button on the watch.
struct TouchControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.touchControl) {
            ControlWidgetButton(action: SendTouchIntent()) {
                Label {
                    Text(.Widgets.touchButton)
                } icon: {
                    Image(systemName: "hand.tap.fill")
                }
            }
        }
        .displayName(.Widgets.touchIntentTitle)
        .description(.Widgets.touchIntentDescription)
    }
}
