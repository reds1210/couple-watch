import SwiftUI
import WidgetKit

@main
struct CoupleWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PartnerWidget()
        PartnerComplication()
        TouchControl()
    }
}

/// Home Screen widget of the iPhone.
struct PartnerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.partner, provider: PartnerProvider()) { entry in
            PartnerWidgetView(snapshot: entry.snapshot)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName(Text(.Widgets.partnerWidgetName))
        .description(Text(.Widgets.partnerWidgetDescription))
        .supportedFamilies([.systemSmall, .systemMedium])
        .pushHandler(WidgetPushTokenHandler.self)
    }
}

private struct PartnerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: PartnerSnapshot

    var body: some View {
        switch family {
        case .systemMedium: PartnerMediumView(snapshot: snapshot)
        default: PartnerSmallView(snapshot: snapshot)
        }
    }
}
