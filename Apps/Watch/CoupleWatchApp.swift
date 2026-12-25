import CoupleKit
import SwiftUI

@main
struct CoupleWatchApp: App {
    private let options = LaunchOptions.current

    var body: some Scene {
        WindowGroup {
            if options.isDemo {
                WatchDemoView(screen: options.screen ?? "home")
            } else {
                WatchHomeView()
            }
        }
    }
}

/// Opens one screen directly, for screenshots.
private struct WatchDemoView: View {
    let screen: String

    var body: some View {
        DemoScreenHost(name: screen) {
            switch screen {
            case "home":
                WatchHomeView()
            case "widgets":
                NavigationStack { WidgetGalleryView() }
            default:
                UnknownScreenView(name: screen)
            }
        }
    }
}
