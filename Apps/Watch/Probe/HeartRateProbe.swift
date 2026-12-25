import CoupleKit
import HealthKit
import Observation
import WatchKit

/// Measures how regularly heart rate samples arrive during a workout session. The haptics measurement uses the
/// same session, because a watch runs only one at a time.
@MainActor
@Observable
final class HeartRateProbe {
    enum Phase {
        case idle
        case running
        /// Stopped, waiting for the tester to save or discard the workout.
        case deciding
        /// Reading the activity rings for another minute.
        case finishing
    }

    enum Activity: CaseIterable {
        case mindAndBody, walking

        var workoutType: HKWorkoutActivityType {
            switch self {
            case .mindAndBody: .mindAndBody
            case .walking: .walking
            }
        }
    }

    static let duration: TimeInterval = 10 * 60

    var activity = Activity.mindAndBody
    private(set) var phase = Phase.idle
    private(set) var startedAt: Date?
    private(set) var meter = SampleGapMeter(start: .now)

    private let health = HealthProbe()
    private var recorder: WorkoutRecorder?
    private var listener: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var lastMeasuredAt: Date?
    private var hasStopped = false
    private var holdsRestarts = false

    init() {}

    /// A running measurement for demo mode.
    init(sampleStart: Date) {
        phase = .running
        startedAt = sampleStart
        meter = SampleGapMeter(start: sampleStart)
        for seconds in [6.0, 11, 16, 24, 29, 34, 39, 44, 50, 55, 60] {
            meter.sampleArrived(at: sampleStart.addingTimeInterval(seconds))
        }
    }

    // MARK: Control

    func start() async {
        guard phase == .idle else { return }
        phase = .running
        do {
            try await health.requestAccess()
        } catch {
            log("authorization failed \(error.probeDescription)")
        }
        let rings = await health.ringSummary()
        log("start activity=\(activity) rings=[\(rings)]")
        let now = Date.now
        startedAt = now
        meter = SampleGapMeter(start: now)
        lastMeasuredAt = nil
        beginSession()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.check(at: .now)
            }
        }
    }

    func stop() {
        guard phase == .running else { return }
        phase = .deciding
        watchdog?.cancel()
        recorder?.stop()
        log("""
            stop samples=\(meter.count) first=\(meter.firstSampleDelay?.probeSeconds ?? "-") \
            longest=\(meter.longestGap.probeSeconds) silence=\(meter.silence(at: .now).probeSeconds) \
            restarts=\(meter.restarts)
            """)
    }

    func finish(saving: Bool) async {
        guard phase == .deciding else { return }
        phase = .finishing
        // Without a recorder the session could not even be created.
        if let recorder { await close(recorder, saving: saving) }
        recorder = nil
        // The system updates the rings with some delay.
        for seconds in [0, 10, 50] {
            try? await Task.sleep(for: .seconds(seconds))
            let rings = await health.ringSummary()
            log("rings after=[\(rings)]")
        }
        startedAt = nil
        phase = .idle
    }

    private func close(_ recorder: WorkoutRecorder, saving: Bool) async {
        // The last samples arrive before the session reports that it has stopped.
        for _ in 0..<50 where !hasStopped {
            try? await Task.sleep(for: .milliseconds(100))
        }
        do {
            try await recorder.endCollection()
            try await recorder.finish(saving: saving)
            log("finished saved=\(saving)")
        } catch {
            recorder.abandon()
            log("finish failed \(error.probeDescription)")
        }
    }

    /// Haptics pause the measurement. Restarting the session meanwhile would hide that.
    func setHapticsPlaying(_ isPlaying: Bool) {
        holdsRestarts = isPlaying
        if !isPlaying { meter.waitAgain(from: .now) }
    }

    // MARK: Session

    private func beginSession() {
        hasStopped = false
        listener?.cancel()
        do {
            let recorder = try WorkoutRecorder(health: health, activity: activity.workoutType)
            self.recorder = recorder
            listener = Task { [weak self] in
                for await event in recorder.events {
                    self?.handle(event)
                }
            }
            Task {
                do {
                    try await recorder.start()
                } catch {
                    log("begin failed \(error.probeDescription) app=\(WKApplication.shared().stateName)")
                }
            }
        } catch {
            log("session failed \(error.probeDescription)")
        }
    }

    private func check(at now: Date) {
        guard phase == .running, let startedAt else { return }
        if now.timeIntervalSince(startedAt) >= Self.duration {
            stop()
        } else if !holdsRestarts, meter.isStalled(at: now) {
            meter.sessionRestarted(at: now)
            log("""
                restart=\(meter.restarts) silence=\(meter.silence(at: now).probeSeconds) \
                app=\(WKApplication.shared().stateName)
                """)
            recorder?.abandon()
            beginSession()
        }
    }

    private func handle(_ event: WorkoutRecorder.Event) {
        switch event {
        case .heartRate(let arrivedAt, let measuredAt):
            // The builder also reports when statistics change without a new sample.
            guard measuredAt == nil || measuredAt != lastMeasuredAt else { return }
            lastMeasuredAt = measuredAt
            let gap = meter.sampleArrived(at: arrivedAt)
            let age = measuredAt.map { arrivedAt.timeIntervalSince($0).probeSeconds } ?? "-"
            log("sample=\(meter.count) gap=\(gap.probeSeconds) age=\(age) app=\(WKApplication.shared().stateName)")
        case .stateChanged(let state):
            log("state=\(state.probeName)")
            if state == .stopped || state == .ended { hasStopped = true }
        case .failed(let error):
            log("failed \(error)")
        }
    }

    private func log(_ message: String) {
        ProbeLog.shared.write(.workout, message)
    }
}

extension WKApplication {
    /// For the log: haptics and networking depend on it.
    var stateName: String {
        switch applicationState {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "unknown"
        }
    }
}
