import CoupleKit
import SwiftUI

@main
struct CoupleApp: App {
    private let options = LaunchOptions.current

    var body: some Scene {
        WindowGroup {
            if options.isDemo {
                PhoneDemoView(screen: options.screen ?? "home")
            } else {
                HomeView()
            }
        }
    }
}

/// Opens one screen directly, for screenshots.
private struct PhoneDemoView: View {
    let screen: String

    var body: some View {
        DemoScreenHost(name: screen) {
            switch screen {
            case "home":
                HomeView()
            case "widgets":
                NavigationStack { WidgetGalleryView() }
            default:
                UnknownScreenView(name: screen)
            }
        }
    }
}
