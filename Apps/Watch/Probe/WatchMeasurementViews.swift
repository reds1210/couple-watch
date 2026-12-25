import CoupleKit
import SwiftUI

struct PollingProbeView: View {
    let polling: PollingProbe
    let settings: ProbeNetworkSettings

    var body: some View {
        ProbeList {
            Section {
                if settings.url(for: settings.pollPath) == nil {
                    Text(.Probe.baseURLMissing).foregroundStyle(.secondary)
                } else {
                    Text(verbatim: settings.baseURL).font(.footnote)
                }
            }
            Section(.Probe.longPollSection) {
                ProbeRow(.Probe.completed, "\(polling.completed) / \(PollingProbe.repetitions)")
                ProbeRow(.Probe.failures, polling.failures.formatted())
                if let duration = polling.lastDuration {
                    ProbeRow(.Probe.lastDuration, seconds: duration)
                }
                Button {
                    if polling.isPolling {
                        polling.stop()
                    } else {
                        polling.startPolling(settings)
                    }
                } label: {
                    Text(polling.isPolling ? .Probe.stop : .Probe.startPolling)
                }
                .disabled(polling.isStreaming)
            }
            Section(.Probe.streamSection) {
                ProbeRow(.Probe.chunks, polling.chunks.formatted())
                ProbeRow(.Probe.longestGap, seconds: polling.longestChunkGap)
                Button {
                    if polling.isStreaming {
                        polling.stop()
                    } else {
                        polling.startStream(settings)
                    }
                } label: {
                    Text(polling.isStreaming ? .Probe.stop : .Probe.startStream)
                }
                .disabled(polling.isPolling)
            }
        }
        .navigationTitle(Text(.Probe.networkTitle))
    }
}

struct WakeProbeView: View {
    let wakes: WakeProbe

    var body: some View {
        ProbeList {
            Section {
                Toggle(isOn: isActive) { Text(.Probe.recordOneDay) }
                if wakes.isActive, let end = wakes.activeUntil {
                    ProbeRow(.Probe.recordUntil, Text(end, format: .dateTime.month().day().hour().minute()))
                }
            } footer: {
                Text(.Probe.wakesHint)
            }
            Section {
                ProbeRow(.Probe.backgroundRefreshes, wakes.refreshes.formatted())
                ProbeRow(.Probe.healthDeliveries, wakes.deliveries.formatted())
                if let lastWake = wakes.lastWake {
                    ProbeRow(.Probe.lastWake, Text(lastWake, style: .time))
                }
            }
        }
        .navigationTitle(Text(.Probe.wakesTitle))
    }

    private var isActive: Binding<Bool> {
        Binding {
            wakes.isActive
        } set: { isOn in
            Task {
                if isOn {
                    await wakes.start()
                } else {
                    await wakes.stop()
                }
            }
        }
    }
}

struct InventoryProbeView: View {
    let inventory: InventoryProbe

    var body: some View {
        ProbeList {
            Section {
                Button {
                    Task { await inventory.read() }
                } label: {
                    Text(.Probe.readHealth)
                }
                .disabled(inventory.isReading)
            } footer: {
                if let readAt = inventory.readAt {
                    Text(.Probe.readAt(time: readAt.clockText))
                }
            }
            ForEach(inventory.rows) { row in
                InventoryRowView(row: row, readAt: inventory.readAt ?? .now)
            }
        }
        .navigationTitle(Text(.Probe.inventoryTitle))
    }
}

private struct InventoryRowView: View {
    let row: HealthProbe.InventoryRow
    let readAt: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.type.name)
            Group {
                if let failure = row.failure {
                    Text(verbatim: failure).foregroundStyle(.red)
                } else if let newest = row.newest {
                    Text(.Probe.inventoryRow(
                        age: Self.ageFormat.format(newest..<max(newest, readAt)),
                        count: row.countInLastDay.formatted()
                    ))
                } else {
                    // HealthKit does not tell the difference between no data and no permission.
                    Text(.Probe.noData)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private static let ageFormat = Date.ComponentsFormatStyle(style: .abbreviated, fields: [.day, .hour, .minute])
}

extension ProbedHealthType {
    var name: LocalizedStringResource {
        switch self {
        case .heartRate: .Probe.typeHeartRate
        case .restingHeartRate: .Probe.typeRestingHeartRate
        case .heartRateVariabilityRMSSD: .Probe.typeVariabilityRmssd
        case .heartRateVariabilitySDNN: .Probe.typeVariabilitySdnn
        case .oxygenSaturation: .Probe.typeOxygen
        case .respiratoryRate: .Probe.typeRespiratoryRate
        case .wristTemperature: .Probe.typeWristTemperature
        case .sleep: .Probe.typeSleep
        case .steps: .Probe.typeSteps
        case .moveEnergy: .Probe.typeMove
        case .exerciseTime: .Probe.typeExercise
        case .standHours: .Probe.typeStand
        case .noise: .Probe.typeNoise
        case .daylight: .Probe.typeDaylight
        }
    }
}

struct WatchPushProbeView: View {
    let push: PushProbe

    var body: some View {
        ProbeList {
            Section {
                PushPermissionRow(push: push)
            }
            Section {
                Button {
                    Task { await push.scheduleTest(after: 5) }
                } label: {
                    Text(.Probe.testNotification)
                }
                .disabled(push.permission != .allowed)
            } footer: {
                Text(.Probe.testNotificationHint)
            }
        }
        .navigationTitle(Text(.Probe.pushTitle))
    }
}
