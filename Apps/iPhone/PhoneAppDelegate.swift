import CoupleKit
import UIKit

final class PhoneAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if !LaunchOptions.current.isDemo {
            PhoneProbe.shared.applicationDidLaunch()
        }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushTokenStore.save(deviceToken, for: .alert)
        PhoneProbe.shared.reloadTokens()
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {
        ProbeLog.shared.write(.push, "registration failed \(error.probeDescription)")
    }

    /// Background pushes, which carry `content-available`.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        PushArrival(userInfo: userInfo).log(at: "background")
        return .noData
    }
}
