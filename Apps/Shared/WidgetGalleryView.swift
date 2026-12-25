import SwiftUI

/// Shows the views of all widgets with sample data. Simulators cannot be told to place a widget, so this is how
/// the screenshots cover them. Colors and margins on a real watch face differ, sizes are close.
struct WidgetGalleryView: View {
    private let snapshot = PartnerSnapshot.sample()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                #if os(iOS)
                GalleryItem(title: .gallerySmall) {
                    PartnerSmallView(snapshot: snapshot)
                        .padding(16)
                        .frame(width: 158, height: 158)
                        .background(.background, in: .rect(cornerRadius: 24))
                }
                GalleryItem(title: .galleryMedium) {
                    PartnerMediumView(snapshot: snapshot)
                        .padding(16)
                        .frame(maxWidth: 338)
                        .frame(height: 158)
                        .background(.background, in: .rect(cornerRadius: 24))
                }
                #endif
                HStack(alignment: .top, spacing: 24) {
                    GalleryItem(title: .galleryCircular) {
                        PartnerCircularView(snapshot: snapshot)
                            .frame(width: 58, height: 58)
                            .background(.quaternary)
                            .clipShape(.circle)
                    }
                    #if os(watchOS)
                    GalleryItem(title: .galleryCorner) {
                        PartnerCornerView(snapshot: snapshot)
                    }
                    #endif
                }
                GalleryItem(title: .galleryRectangular) {
                    PartnerRectangularView(snapshot: snapshot)
                        .frame(width: 164, height: 70)
                }
                GalleryItem(title: .galleryInline) {
                    PartnerInlineView(snapshot: snapshot)
                }
                #if os(watchOS)
                GalleryItem(title: .galleryTouch) {
                    TouchCardView(lastTouch: snapshot.lastTouchDate)
                        .padding(10)
                        .background(.fill.tertiary, in: .rect(cornerRadius: 20))
                }
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
        }
        .navigationTitle(Text(.galleryTitle))
        #if os(iOS)
        .background(Color(.systemGroupedBackground))
        #endif
    }
}

private struct GalleryItem<Content: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            content
        }
    }
}
