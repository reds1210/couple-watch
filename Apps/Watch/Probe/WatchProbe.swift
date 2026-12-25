import CoupleKit
import Foundation

/// Everything the probe measures on the watch. It lives as long as the app, so that measurements continue while the
/// tester moves between screens, and so that background launches find it.
@MainActor
final class WatchProbe {
    static let shared = LaunchOptions.current.isDemo ? WatchProbe.sample() : WatchProbe()

    let heart: HeartRateProbe
    let mindfulness = MindfulnessSession()
    let haptics: HapticProbe
    let polling: PollingProbe
    let wakes: WakeProbe
    let inventory: InventoryProbe
    let push: PushProbe
    let link: ProbeLink

    init(
        heart: HeartRateProbe = HeartRateProbe(),
        polling: PollingProbe = PollingProbe(),
        wakes: WakeProbe = WakeProbe(),
        inventory: InventoryProbe = InventoryProbe(),
        push: PushProbe = PushProbe(),
        link: ProbeLink = ProbeLink()
    ) {
        self.heart = heart
        haptics = HapticProbe(heart: heart, mindfulness: mindfulness)
        self.polling = polling
        self.wakes = wakes
        self.inventory = inventory
        self.push = push
        self.link = link
    }

    private static func sample(now: Date = .now) -> WatchProbe {
        WatchProbe(
            heart: HeartRateProbe(sampleStart: now.addingTimeInterval(-62)),
            polling: PollingProbe(sampleCompleted: 7),
            wakes: WakeProbe(
                sampleEnd: now.addingTimeInterval(15 * 3600),
                lastWake: now.addingTimeInterval(-11 * 60)
            ),
            inventory: InventoryProbe(sampleDate: now),
            push: PushProbe(permission: .allowed),
            link: ProbeLink(networkSettings: ProbeNetworkSettings(baseURL: "https://example.com"))
        )
    }

    /// Starts what has to run from every launch, also in the background.
    func applicationDidLaunch() {
        ProbeLog.shared.writeDeviceInfo()
        link.activate()
        wakes.resume()
        Task { await push.refresh() }
    }
}
