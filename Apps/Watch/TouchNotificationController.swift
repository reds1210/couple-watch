import CoupleKit
import SwiftUI
import UserNotifications
import WatchKit

/// Custom long look for touches. For now it only answers a question of the probe: can haptics be played from here?
final class TouchNotificationController: WKUserNotificationHostingController<TouchNotificationView> {
    private var content = UNNotificationContent()

    override class var isInteractive: Bool { true }

    override var body: TouchNotificationView {
        TouchNotificationView(title: content.title, message: content.body)
    }

    override func didReceive(_ notification: UNNotification) {
        content = notification.request.content
        PushArrival(userInfo: content.userInfo).log(at: "scene app=\(WKApplication.shared().stateName)")
    }
}

struct TouchNotificationView: View {
    let title: String
    let message: String

    static let sample = TouchNotificationView(
        title: String(localized: .Probe.testNotificationTitle),
        message: String(localized: .Probe.testNotificationBody)
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(message)
            Button {
                Task { await playPattern() }
            } label: {
                Label(.Probe.playHaptics, systemImage: "waveform")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .scenePadding(.horizontal)
    }

    /// Three taps, half a second apart.
    private func playPattern() async {
        ProbeLog.shared.write(.haptics, "scene pattern app=\(WKApplication.shared().stateName)")
        for _ in 0..<3 {
            WKInterfaceDevice.current().play(.click)
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}
