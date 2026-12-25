import CoupleKit
import SwiftUI

@main
struct CoupleWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    private let options = LaunchOptions.current

    var body: some Scene {
        WindowGroup {
            if options.isDemo {
                WatchDemoView(request: options.screen ?? "home")
            } else {
                NavigationStack { WatchHomeView() }
            }
        }
        .backgroundTask(.appRefresh(WakeProbe.refreshIdentifier)) {
            await WatchProbe.shared.wakes.refreshFired()
        }
        WKNotificationScene(controller: TouchNotificationController.self, category: PushProbe.touchCategory)
    }
}

/// Opens one screen directly, for screenshots.
private struct WatchDemoView: View {
    let request: String
    private let probe = WatchProbe.shared

    var body: some View {
        DemoScreenHost(request: request) { screen in
            NavigationStack {
                switch screen {
                case "home": WatchHomeView()
                case "widgets": WidgetGalleryView()
                case "probe": WatchProbeView(probe: probe)
                case "probe-heart": HeartRateProbeView(heart: probe.heart)
                case "probe-haptics": HapticProbeView(haptics: probe.haptics)
                case "probe-haptic-types": SingleHapticsView(haptics: probe.haptics)
                case "probe-network": PollingProbeView(polling: probe.polling, settings: probe.link.networkSettings)
                case "probe-wakes": WakeProbeView(wakes: probe.wakes)
                case "probe-health": InventoryProbeView(inventory: probe.inventory)
                case "probe-push": WatchPushProbeView(push: probe.push)
                case "probe-log": ProbeLogView(link: probe.link, sample: .sampleProbeLog)
                case "notification": TouchNotificationView.sample
                default: UnknownScreenView(name: screen)
                }
            }
        }
    }
}
