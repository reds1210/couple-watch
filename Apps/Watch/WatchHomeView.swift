import SwiftUI

/// Placeholder home screen with sample data.
struct WatchHomeView: View {
    private let snapshot = PartnerSnapshot.sample()

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                PartnerPulse(snapshot: snapshot)
                Label {
                    Text(snapshot.mood.name)
                } icon: {
                    Image(systemName: snapshot.mood.symbol)
                        .foregroundStyle(.green)
                }
                .font(.footnote)
                Text(.sampleDataNotice)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                NavigationLink {
                    WidgetGalleryView()
                } label: {
                    Label(.galleryTitle, systemImage: "square.grid.2x2")
                }
                NavigationLink {
                    WatchProbeView(probe: .shared)
                } label: {
                    Label(.Probe.title, systemImage: "stethoscope")
                }
            }
        }
        .navigationTitle(Text(.Widgets.partnerName))
    }
}

private struct PartnerPulse: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.red)
                Text(snapshot.heartRate, format: .number)
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(.Widgets.beatsPerMinute)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(.Widgets.measuredAt(time: snapshot.heartRateDate.clockText))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .privacySensitive()
    }
}
