#if os(macOS)
import CoupleUI
import SwiftUI

extension Snapshot {
    static var all: [Snapshot] { screens + dials + specimens }

    /// The screens that prove the renderer and the foundation.
    private static var screens: [Snapshot] {
        [
            watch("W11-partner-42", .watch42, reference: "W11-partner-42.png", content: PartnerProof()),
            watch("W12-partner-46", .watch46, reference: "W12-partner-46.png", content: PartnerProof()),
            watch("W31-numbers-46", .watch46, reference: "W31-numbers-46.png", content: NumbersProof()),
            watch("W31-numbers-42", .watch42, content: NumbersProof()),
        ]
    }

    /// Only the dials of other screens, at their place in the design picture. Everything else is missing on purpose.
    private static var dials: [Snapshot] {
        [
            ring(
                "dial-rhythm-46", .watch46, radius: 88, center: CGPoint(x: 104, y: 131), reference: "W14-rhythm-46.png",
                .rhythm(taps: Demo.rhythmTaps, elapsed: Demo.rhythmElapsed)
            ),
            ring(
                "dial-voice-42", .watch42, radius: 70, center: CGPoint(x: 93.5, y: 105), reference: "W43-voice-42.png",
                .recording(levels: Demo.voiceLevels)
            ),
            ring(
                "dial-holding-46", .watch46, radius: 88, center: CGPoint(x: 104, y: 131), reference: "W24-hands-46.png",
                .holding(elapsed: Demo.holdingSeconds)
            ),
            ring(
                "dial-date-46", .watch46, radius: 88, center: CGPoint(x: 104, y: 131), reference: "W54-date-46.png",
                .date(firstHour: 18, start: Demo.dateStart, values: Demo.dateHeartRates)
            ),
            ring(
                "dial-sleep-42", .watch42, radius: 79, center: CGPoint(x: 93.5, y: 113), reference: "W32-sleep-42.png",
                .sleep(start: Demo.nightStart, periods: Demo.night)
            ),
            watch("dial-small-46", .watch46, reference: "W15-face-46.png", content: SmallDialProof()),
        ]
    }

    private static func ring(
        _ name: String, _ metrics: ScreenMetrics, radius: CGFloat, center: CGPoint, reference: String,
        _ model: RingDialModel
    ) -> Snapshot {
        watch(
            name, metrics, reference: reference,
            content: CoupleScreen { _ in
                RingDial(model)
                    .frame(width: DialGeometry.side(forRadius: radius))
                    .position(center)
            }
        )
    }

    private static var specimens: [Snapshot] {
        [
            Snapshot(
                name: "specimen-watch-46", size: CGSize(width: 208, height: 470), scale: 2, reference: nil,
                content: AnyView(Specimen().environment(\.screenMetrics, .watch46))
            ),
            Snapshot(
                name: "specimen-phone-375", size: CGSize(width: 375, height: 760), scale: 1, reference: nil,
                content: AnyView(Specimen().environment(\.screenMetrics, .phoneMini))
            ),
        ]
    }
}
#endif
