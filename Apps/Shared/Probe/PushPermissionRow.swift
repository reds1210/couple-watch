import SwiftUI

/// State of the notification permission, with a button while it can still be asked for.
struct PushPermissionRow: View {
    let push: PushProbe

    var body: some View {
        switch push.permission {
        case .unknown:
            ProgressView()
        case .notAsked:
            Button {
                Task { await push.requestPermission() }
            } label: {
                Text(.Probe.allowNotifications)
            }
        case .denied:
            Label(.Probe.notificationsDenied, systemImage: "bell.slash")
                .foregroundStyle(.red)
        case .allowed:
            Label(.Probe.notificationsAllowed, systemImage: "bell.badge")
        }
    }
}
