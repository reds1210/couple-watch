import CoupleKit
import UserNotifications

/// Notification service extension of both the iPhone and the watch app.
/// Placeholder: it passes notifications on unchanged. Decryption needs the pairing key and comes later.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttempt: UNNotificationContent?

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        PushArrival(userInfo: request.content.userInfo).log(at: "service-extension")
        self.contentHandler = contentHandler
        bestAttempt = request.content
        deliver()
    }

    override func serviceExtensionTimeWillExpire() {
        deliver()
    }

    /// Calls the handler exactly once.
    private func deliver() {
        guard let contentHandler, let bestAttempt else { return }
        self.contentHandler = nil
        contentHandler(bestAttempt)
    }
}
