import CoupleKit
import SwiftUI

@main
struct CoupleApp: App {
    @UIApplicationDelegateAdaptor private var delegate: PhoneAppDelegate
    private let options = LaunchOptions.current

    var body: some Scene {
        WindowGroup {
            if options.isDemo {
                PhoneDemoView(request: options.screen ?? "home")
            } else {
                HomeView()
            }
        }
    }
}

/// Opens one screen directly, for screenshots.
private struct PhoneDemoView: View {
    let request: String
    private let probe = PhoneProbe.shared

    var body: some View {
        DemoScreenHost(request: request) { screen in
            switch screen {
            case "home":
                HomeView()
            default:
                NavigationStack {
                    switch screen {
                    case "widgets": WidgetGalleryView()
                    case "probe": PhoneProbeView(probe: probe)
                    case "probe-log": ProbeLogView(link: probe.link, sample: .sampleProbeLog)
                    case "probe-tokens": PushTokensView(probe: probe)
                    case "probe-location": LocationPushView(probe: probe)
                    case "probe-locked": LockedHealthView(lockedHealth: probe.lockedHealth)
                    case "probe-network": NetworkSettingsView(link: probe.link)
                    default: UnknownScreenView(name: screen)
                    }
                }
            }
        }
    }
}
