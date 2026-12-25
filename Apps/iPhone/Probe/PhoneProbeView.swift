import CoupleKit
import SwiftUI

/// Entry to the measurements and results on the iPhone.
struct PhoneProbeView: View {
    let probe: PhoneProbe

    var body: some View {
        List {
            Section {
                NavigationLink {
                    ProbeLogView(link: probe.link)
                } label: {
                    Label(.Probe.logTitle, systemImage: "doc.plaintext")
                }
                NavigationLink {
                    PushTokensView(probe: probe)
                } label: {
                    Label(.Probe.tokensTitle, systemImage: "key")
                }
            }
            Section {
                NavigationLink {
                    LocationPushView(probe: probe)
                } label: {
                    Label(.Probe.locationTitle, systemImage: "location")
                }
                NavigationLink {
                    LockedHealthView(lockedHealth: probe.lockedHealth)
                } label: {
                    Label(.Probe.lockedHealthTitle, systemImage: "lock.iphone")
                }
                NavigationLink {
                    NetworkSettingsView(link: probe.link)
                } label: {
                    Label(.Probe.networkSettingsTitle, systemImage: "network")
                }
            } footer: {
                Text(.Probe.watchMeasuresHint)
            }
        }
        .navigationTitle(Text(.Probe.title))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Tokens for the test pushes. They can be copied, but they never go into the log.
struct PushTokensView: View {
    let probe: PhoneProbe

    var body: some View {
        List {
            Section {
                PushPermissionRow(push: probe.push)
            }
            Section {
                TokenRow(title: .Probe.tokenAlert, token: probe.tokens[.alert])
                TokenRow(title: .Probe.tokenWidgets, token: probe.tokens[.widgets])
                TokenRow(title: .Probe.tokenLocation, token: probe.tokens[.location])
            } header: {
                Text(verbatim: "iPhone")
            }
            Section {
                TokenRow(title: .Probe.tokenAlert, token: probe.link.watchTokens[.alert])
                TokenRow(title: .Probe.tokenWidgets, token: probe.link.watchTokens[.widgets])
            } header: {
                Text(verbatim: "Apple Watch")
            } footer: {
                Text(.Probe.tokensHint)
            }
        }
        .navigationTitle(Text(.Probe.tokensTitle))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { probe.reloadTokens() }
    }
}

private struct TokenRow: View {
    let title: LocalizedStringResource
    let token: String?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Group {
                    if let token {
                        Text(verbatim: token).monospaced()
                    } else {
                        Text(.Probe.tokenMissing)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            }
            Spacer()
            if let token {
                Button {
                    UIPasteboard.general.string = token
                } label: {
                    Label(.Probe.copy, systemImage: "doc.on.doc")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
    }
}

struct LocationPushView: View {
    let probe: PhoneProbe

    var body: some View {
        List {
            Section {
                Button {
                    Task { await probe.checkLocationPushes() }
                } label: {
                    Text(.Probe.checkLocationPush)
                }
                .disabled(probe.isCheckingLocation)
                switch probe.locationOutcome {
                case nil:
                    EmptyView()
                case .registered:
                    Label(.Probe.locationRegistered, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .notAllowed(let reason):
                    OutcomeRow(title: .Probe.locationNotAllowed, detail: reason)
                case .failed(let error):
                    OutcomeRow(title: .Probe.locationFailed, detail: error)
                }
            } footer: {
                Text(.Probe.locationHint)
            }
        }
        .navigationTitle(Text(.Probe.locationTitle))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct OutcomeRow: View {
    let title: LocalizedStringResource
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
            Text(verbatim: detail)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
    }
}

struct LockedHealthView: View {
    let lockedHealth: LockedHealthProbe

    var body: some View {
        List {
            Section {
                Button {
                    Task { await lockedHealth.run() }
                } label: {
                    Text(.Probe.startLockedTest)
                }
                .disabled(lockedHealth.isRunning)
            } footer: {
                Text(.Probe.lockedTestHint)
            }
            Section {
                ForEach(lockedHealth.readings) { reading in
                    HStack {
                        Image(systemName: reading.isUnlocked ? "lock.open" : "lock.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                            .accessibilityLabel(Text(reading.isUnlocked ? .Probe.unlocked : .Probe.locked))
                        Text(reading.date, format: .dateTime.hour().minute().second())
                            .monospacedDigit()
                        Spacer()
                        if let failure = reading.failure {
                            Text(verbatim: failure).foregroundStyle(.red)
                        } else {
                            Text(.Probe.readable).foregroundStyle(.green)
                        }
                    }
                    .font(.footnote)
                }
            }
        }
        .navigationTitle(Text(.Probe.lockedHealthTitle))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Where the watch sends its test requests.
struct NetworkSettingsView: View {
    let link: ProbeLink
    @State private var settings: ProbeNetworkSettings

    init(link: ProbeLink) {
        self.link = link
        _settings = State(initialValue: link.networkSettings)
    }

    var body: some View {
        Form {
            Section(.Probe.baseURL) {
                TextField(text: $settings.baseURL, prompt: Text(verbatim: "https://example.com")) {
                    Text(.Probe.baseURL)
                }
                .keyboardType(.URL)
            }
            Section {
                PathField(title: .Probe.healthPath, path: $settings.healthPath)
                PathField(title: .Probe.pollPath, path: $settings.pollPath)
                PathField(title: .Probe.streamPath, path: $settings.streamPath)
            } footer: {
                Text(.Probe.pathsHint)
            }
            Section {
                Button {
                    link.update(networkSettings: settings)
                } label: {
                    Text(.Probe.sendToWatch)
                }
                .disabled(settings == link.networkSettings || settings.url(for: settings.healthPath) == nil)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .navigationTitle(Text(.Probe.networkSettingsTitle))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PathField: View {
    let title: LocalizedStringResource
    @Binding var path: String

    var body: some View {
        LabeledContent {
            TextField(text: $path) { Text(title) }
                .multilineTextAlignment(.trailing)
                .font(.footnote.monospaced())
        } label: {
            Text(title)
        }
    }
}
