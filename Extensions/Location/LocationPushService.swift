import CoreLocation
import CoupleKit

/// Woken by a `location` push when the partner asks where this phone is.
/// Placeholder: it finishes at once. Reading, encrypting and uploading the position comes later.
final class LocationPushService: NSObject, CLLocationPushServiceExtension {
    func didReceiveLocationPushPayload(_ payload: [String: Any], completion: @escaping @Sendable () -> Void) {
        ProbeLog.shared.write(.location, "location push arrived")
        completion()
    }

    func serviceExtensionWillTerminate() {}
}
