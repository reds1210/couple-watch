#if os(macOS)
import CoupleUI
import SwiftUI

// Screens that exist only to prove the renderer and the foundation against the design pictures. The real screens belong
// into the library once the design is settled.

/// W11 and W12.
struct PartnerProof: View {
    var body: some View {
        CoupleScreen { metrics in
            DayDial(Demo.dayDial)
                .frame(width: DialGeometry.side(forRadius: metrics.dialRadius))
                .overlay { readout(unit: metrics.dialRadius / DialGeometry.referenceRadius) }
                .position(metrics.watchDialCenter)
                .overlay(alignment: .topLeading) {
                    Text(verbatim: "\(Demo.partnerName) \(TimeWording.clock(Demo.now, in: Demo.partnerTimeZone))")
                        .font(.b612(.bold, size: 13.5, relativeTo: .title3))
                        .frame(height: metrics.watchClockCenter * 2)
                        .padding(.leading, metrics.value(20, 22))
                }
                .overlay(alignment: .bottom) {
                    HStack {
                        Text(
                            verbatim: L10n.sleep(
                                TimeWording.duration(minutes: Demo.sleepMinutes), isShort: metrics.size.width < 198
                            )
                        )
                        Spacer()
                        Text(verbatim: Demo.mood)
                    }
                    .typeStyle(.label)
                    .frame(height: 36)
                    .padding(.horizontal, metrics.value(20, 22))
                }
        }
    }

    /// The number stands on the middle of the dial, the rest hangs below it.
    private func readout(unit: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: "\(Demo.heartRate)")
                .typeStyle(.dialNumber)
            Text(verbatim: "BPM")
                .font(.b612(.bold, size: 11.5 * unit, relativeTo: .caption))
                .padding(.top, -2 * unit)
            Text(verbatim: TimeWording.text(for: Demo.heartRateTime, now: Demo.now))
                .font(.b612(.regular, size: 11.5 * unit, relativeTo: .caption))
                .foregroundStyle(Palette.mist)
        }
        .alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] }
    }
}

/// W31.
struct NumbersProof: View {
    var body: some View {
        CoupleScreen { metrics in
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: L10n.today(Demo.partnerName))
                    .typeStyle(.title)
                    .frame(height: metrics.watchClockCenter * 2)
                    .padding(.leading, 5)
                    .padding(.bottom, -5)
                ForEach(Demo.weekRows) { row in
                    WeekRangeRow(row, now: Demo.now, calendar: Demo.partnerCalendar)
                        .overlay(alignment: .top) { Hairline() }
                }
            }
            .padding(.leading, metrics.value(16, 18))
            .padding(.trailing, metrics.value(15, 17))
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// The small dial at the sizes of W15 (complication, 50 points), W16 (card, 74) and W41 (button, 78). The complication is
/// at its place in W15. Next to it is what a watch face with a single tint colour makes of it: only the shape is left.
struct SmallDialProof: View {
    var body: some View {
        ZStack {
            Color.black
            SmallDial(partnerHour: Demo.dayDial.partnerHour, sleep: [Demo.sleep], face: Palette.dial)
                .frame(width: 50)
                .position(x: 48, y: 204)
            Color.white
                .frame(width: 50, height: 50)
                .mask { SmallDial(partnerHour: 3, sleep: [Demo.sleep], face: nil) }
                .position(x: 104, y: 204)
            SmallDial(partnerHour: Demo.dayDial.partnerHour, sleep: [Demo.sleep])
                .frame(width: 74)
                .position(x: 52, y: 100)
            SmallDial(ticks: .sparse)
                .frame(width: 78)
                .position(x: 150, y: 100)
        }
        .frame(width: 208, height: 248)
    }
}

/// Every type style and button, to check fonts, weights and colours.
struct Specimen: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(TypeStyle.allCases, id: \.self) { style in
                Text(verbatim: "小滿 72 BPM")
                    .typeStyle(style)
                    .foregroundStyle(style == .secondary || style == .footnote ? Palette.mist : Palette.cream)
            }
            button("主要按鈕", .primary)
            button("次要按鈕", .secondary)
            button("停用的按鈕", .primary).disabled(true)
            button("打電話", .alert)
            button("解除配對並刪除資料", .destructive)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.dial)
        .taiwaneseGlyphs()
    }

    private func button(_ title: String, _ kind: CapsuleButtonStyle.Kind) -> some View {
        Button {
        } label: {
            Text(verbatim: title)
        }
        .buttonStyle(.couple(kind))
    }
}
#endif
