import CoupleKit
import Observation
import UserNotifications
#if os(watchOS)
import WatchKit
#else
import UIKit
#endif

/// Permission for notifications, registration for pushes, and a local test notification.
@MainActor
@Observable
final class PushProbe {
    /// Notification category of a touch, see section 6 of `docs/protocol.md`.
    nonisolated static let touchCategory = "TOUCH"

    enum Permission {
        case unknown, notAsked, denied, allowed
    }

    private(set) var permission: Permission

    /// Pass a value for demo mode, where the system is never asked.
    init(permission: Permission = .unknown) {
        self.permission = permission
    }

    /// Call at every launch: tokens can change at any time.
    func refresh() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        permission = switch settings.authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
        if permission == .allowed { register() }
    }

    func requestPermission() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            ProbeLog.shared.write(.push, "authorization failed \(error.probeDescription)")
        }
        await refresh()
    }

    private func register() {
        #if os(watchOS)
        WKApplication.shared().registerForRemoteNotifications()
        #else
        UIApplication.shared.registerForRemoteNotifications()
        #endif
    }

    /// Shows the custom notification scene without a server. Local notifications skip the service extension.
    func scheduleTest(after seconds: TimeInterval) async {
        let content = UNMutableNotificationContent()
        content.title = String(localized: .Probe.testNotificationTitle)
        content.body = String(localized: .Probe.testNotificationBody)
        content.categoryIdentifier = Self.touchCategory
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        )
        do {
            try await UNUserNotificationCenter.current().add(request)
            ProbeLog.shared.write(.push, "local test in \(seconds.probeSeconds) s")
        } catch {
            ProbeLog.shared.write(.push, "local test failed \(error.probeDescription)")
        }
    }
}
