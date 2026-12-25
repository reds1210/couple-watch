import SwiftUI

/// Placeholder home screen with sample data.
struct HomeView: View {
    private let snapshot = PartnerSnapshot.sample()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PartnerStatusRow(snapshot: snapshot)
                } footer: {
                    Text(.sampleDataNotice)
                }
                Section(.developerSection) {
                    NavigationLink {
                        WidgetGalleryView()
                    } label: {
                        Label(.galleryTitle, systemImage: "square.grid.2x2")
                    }
                    NavigationLink {
                        PhoneProbeView(probe: .shared)
                    } label: {
                        Label(.Probe.title, systemImage: "stethoscope")
                    }
                }
            }
            .navigationTitle(Text(.homeTitle))
        }
    }
}

private struct PartnerStatusRow: View {
    let snapshot: PartnerSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.red)
                Text(snapshot.heartRate, format: .number)
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(.Widgets.beatsPerMinute)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(.Widgets.measuredAt(time: snapshot.heartRateDate.clockText))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .privacySensitive()
            HStack {
                Label {
                    Text(snapshot.mood.name)
                } icon: {
                    Image(systemName: snapshot.mood.symbol)
                        .foregroundStyle(.green)
                }
                Spacer()
                Text(.Widgets.lastTouch(time: snapshot.lastTouchDate.clockText))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }
}
