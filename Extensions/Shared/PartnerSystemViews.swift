#if os(iOS)
import SwiftUI
import WidgetKit

struct PartnerSmallView: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(.Widgets.partnerName)
                    .font(.headline)
                Spacer()
                Image(systemName: snapshot.mood.symbol)
                    .foregroundStyle(.green)
                    .accessibilityLabel(Text(snapshot.mood.name))
            }
            Spacer(minLength: 4)
            HeartRateReading(snapshot: snapshot)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct PartnerMediumView: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        HStack(spacing: 16) {
            PartnerSmallView(snapshot: snapshot)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(snapshot.mood.name)
                } icon: {
                    Image(systemName: snapshot.mood.symbol)
                        .foregroundStyle(.green)
                }
                .font(.subheadline)
                Text(.Widgets.lastTouch(time: snapshot.lastTouchDate.clockText))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(intent: SendTouchIntent()) {
                    Label {
                        Text(.Widgets.touchButton)
                    } icon: {
                        Image(systemName: "hand.tap.fill")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

private struct HeartRateReading: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.red)
                    .widgetAccentable()
                Text(snapshot.heartRate, format: .number)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(.Widgets.beatsPerMinute)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(.Widgets.measuredAt(time: snapshot.heartRateDate.clockText))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .privacySensitive()
    }
}
#endif
