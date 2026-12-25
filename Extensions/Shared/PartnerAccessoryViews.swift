import SwiftUI
import WidgetKit

// One view per accessory family, so that the demo gallery in the apps can show them without a watch face.
// Health numbers are privacy sensitive and always come with the time they were measured.

struct PartnerCircularView: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -1) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 10))
                    .widgetAccentable()
                Text(snapshot.heartRate, format: .number)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(snapshot.heartRateDate, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .privacySensitive()
        }
    }
}

#if os(watchOS)
struct PartnerCornerView: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        Text(snapshot.heartRate, format: .number)
            .font(.system(size: 22, weight: .semibold, design: .rounded))
            .privacySensitive()
            .widgetCurvesContent()
            .widgetLabel {
                Text(.Widgets.measuredAt(time: snapshot.heartRateDate.clockText))
                    .privacySensitive()
            }
    }
}
#endif

struct PartnerRectangularView: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                Text(.Widgets.partnerName)
            }
            .font(.headline)
            .widgetAccentable()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(snapshot.heartRate, format: .number)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                Text(.Widgets.beatsPerMinute)
                    .font(.caption2)
                Text(.Widgets.measuredAt(time: snapshot.heartRateDate.clockText))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .privacySensitive()
            Label {
                Text(snapshot.mood.name)
            } icon: {
                Image(systemName: snapshot.mood.symbol)
            }
            .font(.caption2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PartnerInlineView: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        Label {
            Text(.Widgets.inlineHeartRate(bpm: snapshot.heartRate, time: snapshot.heartRateDate.clockText))
        } icon: {
            Image(systemName: "heart.fill")
        }
        .privacySensitive()
    }
}

/// Smart Stack card with a button that works without opening the app.
struct TouchCardView: View {
    let lastTouch: Date?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(.Widgets.partnerName)
                    .font(.headline)
                    .widgetAccentable()
                if let lastTouch {
                    Text(.Widgets.lastTouch(time: lastTouch.clockText))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text(.Widgets.noTouchYet)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button(intent: SendTouchIntent()) {
                Label {
                    Text(.Widgets.touchButton)
                } icon: {
                    Image(systemName: "hand.tap.fill")
                }
                .labelStyle(.iconOnly)
            }
            .buttonBorderShape(.circle)
            .tint(.accentColor)
        }
    }
}
