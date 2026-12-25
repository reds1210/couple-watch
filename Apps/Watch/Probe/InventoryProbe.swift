import CoupleKit
import Foundation
import Observation

/// Finds out which health data the watch keeps itself, how old it is and how much there is of a day.
@MainActor
@Observable
final class InventoryProbe {
    private(set) var rows: [HealthProbe.InventoryRow] = []
    private(set) var readAt: Date?
    private(set) var isReading = false

    private let health = HealthProbe()

    init() {}

    /// Results for demo mode.
    init(sampleDate: Date) {
        readAt = sampleDate
        rows = [
            .init(type: .heartRate, newest: sampleDate.addingTimeInterval(-3 * 60), countInLastDay: 291),
            .init(type: .restingHeartRate, newest: sampleDate.addingTimeInterval(-5 * 3600), countInLastDay: 1),
            .init(type: .heartRateVariabilityRMSSD, newest: sampleDate.addingTimeInterval(-2 * 3600), countInLastDay: 9),
            .init(type: .heartRateVariabilitySDNN, newest: sampleDate.addingTimeInterval(-2 * 3600), countInLastDay: 9),
            .init(type: .oxygenSaturation, newest: nil, countInLastDay: 0),
            .init(type: .respiratoryRate, newest: sampleDate.addingTimeInterval(-8 * 3600), countInLastDay: 24),
            .init(type: .steps, newest: sampleDate.addingTimeInterval(-9 * 60), countInLastDay: 88),
        ]
    }

    func read() async {
        guard !isReading else { return }
        isReading = true
        defer { isReading = false }
        do {
            try await health.requestAccess()
        } catch {
            log("authorization failed \(error.probeDescription)")
        }
        let now = Date.now
        rows = await health.inventory(now: now)
        readAt = now
        for row in rows {
            let age = row.newest.map { now.timeIntervalSince($0).probeSeconds } ?? "-"
            log("type=\(row.id) age=\(age) samples_24h=\(row.countInLastDay) error=\(row.failure ?? "-")")
        }
        // Whether a summary exists is the question here, not its values.
        let rings = await health.ringSummary(now: now)
        log("type=rings available=\(rings.contains("move="))")
    }

    private func log(_ message: String) {
        ProbeLog.shared.write(.health, message)
    }
}
