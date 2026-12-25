import SwiftUI
import WidgetKit

struct PartnerEntry: TimelineEntry {
    let date: Date
    let snapshot: PartnerSnapshot
}

struct PartnerProvider: TimelineProvider {
    func placeholder(in context: Context) -> PartnerEntry {
        PartnerEntry(date: .now, snapshot: .sample())
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (PartnerEntry) -> Void) {
        completion(PartnerEntry(date: .now, snapshot: .sample()))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<PartnerEntry>) -> Void) {
        completion(Timeline(entries: [PartnerEntry(date: .now, snapshot: .sample())], policy: .never))
    }
}

/// Complications on the watch, Lock Screen widgets on the iPhone. A tap opens the app.
struct PartnerComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.complication, provider: PartnerProvider()) { entry in
            PartnerComplicationView(snapshot: entry.snapshot)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(Text(.Widgets.partnerWidgetName))
        .description(Text(.Widgets.partnerWidgetDescription))
        .supportedFamilies(Self.families)
        .pushHandler(WidgetPushTokenHandler.self)
    }

    private static var families: [WidgetFamily] {
        #if os(watchOS)
        [.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline]
        #else
        [.accessoryCircular, .accessoryRectangular, .accessoryInline]
        #endif
    }
}

private struct PartnerComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: PartnerSnapshot

    var body: some View {
        switch family {
        #if os(watchOS)
        case .accessoryCorner: PartnerCornerView(snapshot: snapshot)
        #endif
        case .accessoryRectangular: PartnerRectangularView(snapshot: snapshot)
        case .accessoryInline: PartnerInlineView(snapshot: snapshot)
        default: PartnerCircularView(snapshot: snapshot)
        }
    }
}
