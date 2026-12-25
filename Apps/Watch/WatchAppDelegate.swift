import CoupleKit
import WatchKit

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        guard !LaunchOptions.current.isDemo else { return }
        WatchProbe.shared.applicationDidLaunch()
    }

    func didRegisterForRemoteNotifications(withDeviceToken deviceToken: Data) {
        PushTokenStore.save(deviceToken, for: .alert)
        WatchProbe.shared.link.publish()
    }

    func didFailToRegisterForRemoteNotificationsWithError(_ error: any Error) {
        ProbeLog.shared.write(.push, "registration failed \(error.probeDescription)")
    }

    /// Background pushes, which carry `content-available`.
    func didReceiveRemoteNotification(_ userInfo: [AnyHashable: Any]) async -> WKBackgroundFetchResult {
        PushArrival(userInfo: userInfo).log(at: "background app=\(WKApplication.shared().stateName)")
        return .noData
    }

    /// The probe does not continue a workout after a crash, but the session must not keep running.
    func handleActiveWorkoutRecovery() {
        ProbeLog.shared.write(.workout, "recovered after a crash")
        Task { await HealthProbe().endRecoveredWorkout() }
    }
}
