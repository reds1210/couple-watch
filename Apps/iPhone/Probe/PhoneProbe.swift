import CoupleKit
import Foundation
import Observation

/// Everything the probe measures on the iPhone.
@MainActor
@Observable
final class PhoneProbe {
    static let shared = LaunchOptions.current.isDemo ? PhoneProbe.sample() : PhoneProbe()

    let push: PushProbe
    let link: ProbeLink
    let lockedHealth: LockedHealthProbe
    private(set) var locationOutcome: LocationPushProbe.Outcome?
    private(set) var isCheckingLocation = false
    private(set) var tokens: [PushTokenKind: String]

    init(
        push: PushProbe = PushProbe(),
        link: ProbeLink = ProbeLink(),
        lockedHealth: LockedHealthProbe = LockedHealthProbe(),
        locationOutcome: LocationPushProbe.Outcome? = nil,
        tokens: [PushTokenKind: String] = [:]
    ) {
        self.push = push
        self.link = link
        self.lockedHealth = lockedHealth
        self.locationOutcome = locationOutcome
        self.tokens = tokens
    }

    private static func sample(now: Date = .now) -> PhoneProbe {
        let token = String(repeating: "0123456789abcdef", count: 4)
        return PhoneProbe(
            push: PushProbe(permission: .allowed),
            link: ProbeLink(
                networkSettings: ProbeNetworkSettings(baseURL: "https://example.com"),
                watchTokens: [.alert: token],
                watchLogDate: now
            ),
            lockedHealth: LockedHealthProbe(sampleStart: now.addingTimeInterval(-60)),
            locationOutcome: .registered,
            tokens: [.alert: token, .widgets: token, .location: token]
        )
    }

    func applicationDidLaunch() {
        ProbeLog.shared.writeDeviceInfo()
        reloadTokens()
        link.activate()
        Task { await push.refresh() }
    }

    func reloadTokens() {
        guard !LaunchOptions.current.isDemo else { return }
        tokens = PushTokenStore.all()
    }

    func checkLocationPushes() async {
        guard !isCheckingLocation else { return }
        isCheckingLocation = true
        locationOutcome = await LocationPushProbe.run()
        isCheckingLocation = false
        reloadTokens()
    }
}
