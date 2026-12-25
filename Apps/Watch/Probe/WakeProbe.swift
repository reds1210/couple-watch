import CoupleKit
import Foundation
import Observation
import WatchKit

/// Logs every background refresh and every HealthKit background delivery for a day. The watch only wakes the app
/// while one of its complications is on the current face.
@MainActor
@Observable
final class WakeProbe {
    nonisolated static let refreshIdentifier = "probe.refresh"
    private static let refreshInterval: TimeInterval = 15 * 60
    private static let duration: TimeInterval = 24 * 60 * 60

    private(set) var activeUntil: Date?
    private(set) var refreshes = 0
    private(set) var deliveries = 0
    private(set) var lastWake: Date?

    private let health = HealthProbe()
    private let defaults = UserDefaults.standard
    private var isObserving = false

    init() {
        activeUntil = defaults.object(forKey: "probe.wake.until") as? Date
        refreshes = defaults.integer(forKey: "probe.wake.refreshes")
        deliveries = defaults.integer(forKey: "probe.wake.deliveries")
        lastWake = defaults.object(forKey: "probe.wake.last") as? Date
    }

    /// A measurement in progress for demo mode.
    init(sampleEnd: Date, lastWake: Date) {
        activeUntil = sampleEnd
        refreshes = 31
        deliveries = 12
        self.lastWake = lastWake
    }

    var isActive: Bool { activeUntil.map { $0 > .now } ?? false }

    // MARK: Control

    func start() async {
        do {
            try await health.requestAccess()
        } catch {
            log("authorization failed \(error.probeDescription)")
        }
        activeUntil = .now.addingTimeInterval(Self.duration)
        refreshes = 0
        deliveries = 0
        lastWake = nil
        save()
        log("start")
        for failure in await health.enableBackgroundDelivery() {
            log("delivery refused \(failure)")
        }
        observe()
        scheduleRefresh()
    }

    func stop() async {
        log("stop refreshes=\(refreshes) deliveries=\(deliveries)")
        activeUntil = nil
        save()
        await health.disableBackgroundDelivery()
    }

    /// Call at every launch. HealthKit launches the app in the background and expects the queries to be there.
    func resume() {
        guard activeUntil != nil else { return }
        if isActive {
            log("launched app=\(WKApplication.shared().stateName)")
            observe()
            scheduleRefresh()
        } else {
            Task { await stop() }
        }
    }

    // MARK: Events

    func refreshFired() {
        guard isActive else { return }
        refreshes += 1
        lastWake = .now
        save()
        log("refresh=\(refreshes) app=\(WKApplication.shared().stateName)")
        scheduleRefresh()
    }

    private func observe() {
        guard !isObserving else { return }
        isObserving = true
        health.observeChanges { [weak self] type, isFirstCall in
            await self?.delivered(type, isFirstCall: isFirstCall)
        }
    }

    private func delivered(_ type: ProbedHealthType, isFirstCall: Bool) {
        guard isActive else { return }
        let state = WKApplication.shared().stateName
        log("health type=\(type.rawValue) first=\(isFirstCall) app=\(state)")
        if !isFirstCall || state == "background" {
            deliveries += 1
            lastWake = .now
            save()
        }
    }

    private func scheduleRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: .now.addingTimeInterval(Self.refreshInterval),
            userInfo: Self.refreshIdentifier as NSString
        ) { @Sendable error in
            if let error {
                ProbeLog.shared.write(.wake, "schedule failed \(error.probeDescription)")
            }
        }
    }

    private func save() {
        defaults.set(activeUntil, forKey: "probe.wake.until")
        defaults.set(refreshes, forKey: "probe.wake.refreshes")
        defaults.set(deliveries, forKey: "probe.wake.deliveries")
        defaults.set(lastWake, forKey: "probe.wake.last")
    }

    private func log(_ message: String) {
        ProbeLog.shared.write(.wake, message)
    }
}
