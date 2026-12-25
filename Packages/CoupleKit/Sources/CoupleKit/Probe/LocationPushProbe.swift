#if os(iOS)
import CoreLocation

/// Checks whether this device can receive location pushes. That takes the location push entitlement in the
/// provisioning profile and permission to read the location at any time.
public enum LocationPushProbe {
    public enum Outcome: Equatable, Sendable {
        case registered
        case notAllowed(String)
        case failed(String)
    }

    /// Asks for permission if necessary. The token goes into `PushTokenStore`, never into the log.
    @MainActor
    public static func run() async -> Outcome {
        let outcome = await register()
        switch outcome {
        case .registered: ProbeLog.shared.write(.location, "startMonitoringLocationPushes succeeded")
        case .notAllowed(let reason): ProbeLog.shared.write(.location, "not allowed: \(reason)")
        case .failed(let error): ProbeLog.shared.write(.location, "startMonitoringLocationPushes failed \(error)")
        }
        return outcome
    }

    @MainActor
    private static func register() async -> Outcome {
        // The request for permission lives as long as this object.
        let permission = CLServiceSession(authorization: .always)
        defer { permission.invalidate() }
        do {
            for try await diagnostic in permission.diagnostics {
                if let reason = denial(diagnostic) { return .notAllowed(reason) }
                if !diagnostic.authorizationRequestInProgress { break }
            }
            PushTokenStore.save(try await requestToken(), for: .location)
            return .registered
        } catch {
            return .failed(error.probeDescription)
        }
    }

    @MainActor
    private static func requestToken() async throws -> Data {
        let manager = CLLocationManager()
        defer { withExtendedLifetime(manager) {} }
        return try await withCheckedThrowingContinuation { continuation in
            // Without @Sendable the closure would insist on the main thread.
            manager.startMonitoringLocationPushes { @Sendable token, error in
                if let token {
                    continuation.resume(returning: token)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.featureUnsupported))
                }
            }
        }
    }

    private static func denial(_ diagnostic: CLServiceSession.Diagnostic) -> String? {
        if diagnostic.authorizationDeniedGlobally { return "location services are off" }
        if diagnostic.authorizationRestricted { return "restricted" }
        if diagnostic.authorizationDenied { return "denied" }
        if diagnostic.alwaysAuthorizationDenied { return "always denied" }
        return nil
    }
}
#endif
