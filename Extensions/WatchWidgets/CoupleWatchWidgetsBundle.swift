import SwiftUI
import WidgetKit

@main
struct CoupleWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PartnerComplication()
        TouchWidget()
        TouchControl()
    }
}

/// Smart Stack widget with a button. On a watch face the button does not work, a tap opens the app instead,
/// so this widget is separate from the complication set.
struct TouchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.touch, provider: TouchProvider()) { entry in
            TouchCardView(lastTouch: entry.lastTouch)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(Text(.Widgets.touchIntentTitle))
        .description(Text(.Widgets.touchIntentDescription))
        .supportedFamilies([.accessoryRectangular])
    }
}

struct TouchEntry: TimelineEntry {
    let date: Date
    let lastTouch: Date?
}

struct TouchProvider: TimelineProvider {
    func placeholder(in context: Context) -> TouchEntry {
        TouchEntry(date: .now, lastTouch: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (TouchEntry) -> Void) {
        completion(TouchEntry(date: .now, lastTouch: TouchHistory.lastTouch))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TouchEntry>) -> Void) {
        completion(Timeline(entries: [TouchEntry(date: .now, lastTouch: TouchHistory.lastTouch)], policy: .never))
    }
}
