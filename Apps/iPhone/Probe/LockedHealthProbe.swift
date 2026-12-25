import CoupleKit
import Observation
import UIKit

/// Reads HealthKit every other second while the tester locks the phone, to see from when on it is refused.
@MainActor
@Observable
final class LockedHealthProbe {
    struct Reading: Identifiable {
        let id: Int
        let date: Date
        /// Whether protected files are available, which ends some seconds after locking.
        let isUnlocked: Bool
        let failure: String?
    }

    private(set) var readings: [Reading] = []
    private(set) var isRunning = false

    private let health = HealthProbe()

    init() {}

    /// Results for demo mode.
    init(sampleStart: Date) {
        readings = (0..<8).map { number in
            Reading(
                id: number,
                date: sampleStart.addingTimeInterval(Double(number) * 2),
                isUnlocked: number < 5,
                failure: number < 5 ? nil : "com.apple.healthkit#6"
            )
        }
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        readings = []
        do {
            try await health.requestAccess()
        } catch {
            log("authorization failed \(error.probeDescription)")
        }
        log("locked test start")
        let reader = Task { await readRepeatedly() }
        // iOS gives an app about 30 seconds after it leaves the foreground.
        let assertion = UIApplication.shared.beginBackgroundTask(withName: "probe.locked-health") {
            reader.cancel()
        }
        await reader.value
        log("locked test end")
        isRunning = false
        UIApplication.shared.endBackgroundTask(assertion)
    }

    private func readRepeatedly() async {
        for number in 0..<30 where !Task.isCancelled {
            var failure: String?
            do {
                _ = try await health.newestSampleDate(of: .steps)
            } catch {
                failure = error.probeDescription
            }
            let isUnlocked = UIApplication.shared.isProtectedDataAvailable
            readings.append(Reading(id: number, date: .now, isUnlocked: isUnlocked, failure: failure))
            log("locked read=\(number) unlocked=\(isUnlocked) error=\(failure ?? "-")")
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func log(_ message: String) {
        ProbeLog.shared.write(.health, message)
    }
}
