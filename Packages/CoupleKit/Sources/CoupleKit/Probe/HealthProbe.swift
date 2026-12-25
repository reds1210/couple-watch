#if os(iOS) || os(watchOS)
import HealthKit
import Synchronization

/// Reads the HealthKit store of this device for the probe. Only times and counts leave this type, except for the
/// activity rings, which the workout measurement compares before and after.
public struct HealthProbe: Sendable {
    public struct InventoryRow: Identifiable, Sendable {
        public let type: ProbedHealthType
        /// End of the newest sample, `nil` when nothing can be read.
        public let newest: Date?
        public let countInLastDay: Int
        public let failure: String?

        public var id: String { type.id }

        public init(type: ProbedHealthType, newest: Date?, countInLastDay: Int, failure: String? = nil) {
            self.type = type
            self.newest = newest
            self.countInLastDay = countInLastDay
            self.failure = failure
        }
    }

    let store = HKHealthStore()

    public init() {}

    /// Asks for every type at once. HealthKit never tells whether reading was allowed.
    public func requestAccess() async throws {
        var typesToRead: Set<HKObjectType> = [HKObjectType.activitySummaryType()]
        for type in ProbedHealthType.allCases {
            typesToRead.insert(type.sampleType)
        }
        try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: typesToRead)
    }

    // MARK: Inventory

    public func inventory(now: Date = .now) async -> [InventoryRow] {
        var rows: [InventoryRow] = []
        for type in ProbedHealthType.allCases {
            rows.append(await row(for: type, now: now))
        }
        return rows
    }

    private func row(for type: ProbedHealthType, now: Date) async -> InventoryRow {
        do {
            let newest = try await newestSampleDate(of: type)
            let lastDay = HKQuery.predicateForSamples(withStart: now.addingTimeInterval(-86_400), end: now)
            let samples = try await HKSampleQueryDescriptor(
                predicates: [.sample(type: type.sampleType, predicate: lastDay)],
                sortDescriptors: []
            ).result(for: store)
            return InventoryRow(type: type, newest: newest, countInLastDay: samples.count)
        } catch {
            return InventoryRow(type: type, newest: nil, countInLastDay: 0, failure: error.probeDescription)
        }
    }

    public func newestSampleDate(of type: ProbedHealthType) async throws -> Date? {
        try await HKSampleQueryDescriptor(
            predicates: [.sample(type: type.sampleType)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        ).result(for: store).first?.endDate
    }

    // MARK: Activity rings

    /// Today's rings as a log text, for example `move=320/500 ex=20/30 stand=8/12`.
    public func ringSummary(now: Date = .now) async -> String {
        var today = Calendar.current.dateComponents([.era, .year, .month, .day], from: now)
        today.calendar = Calendar.current
        do {
            let descriptor = HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: today))
            guard let summary = try await descriptor.result(for: store).first else { return "none" }
            return Self.describe(summary)
        } catch {
            return "failed \(error.probeDescription)"
        }
    }

    private static func describe(_ summary: HKActivitySummary) -> String {
        func ring(_ name: String, _ value: HKQuantity, _ goal: HKQuantity?, _ unit: HKUnit) -> String {
            let goalText = goal.map { $0.doubleValue(for: unit).probeSeconds } ?? "-"
            return "\(name)=\(value.doubleValue(for: unit).probeSeconds)/\(goalText)"
        }
        return [
            ring("move", summary.activeEnergyBurned, summary.activeEnergyBurnedGoal, .kilocalorie()),
            ring("ex", summary.appleExerciseTime, summary.exerciseTimeGoal, .minute()),
            ring("stand", summary.appleStandHours, summary.standHoursGoal, .count()),
        ].joined(separator: " ")
    }

    #if os(watchOS)
    /// After a crash the system keeps the workout session running until the app takes care of it.
    public func endRecoveredWorkout() async {
        guard let session = try? await store.recoverActiveWorkoutSession() else { return }
        session.associatedWorkoutBuilder().discardWorkout()
        session.end()
    }
    #endif

    // MARK: Background delivery

    /// Must run at every launch while the measurement is active, otherwise HealthKit has nobody to call.
    /// `onChange` gets the type and whether this is the first call since launch, which comes without new data.
    public func observeChanges(onChange: @escaping @Sendable (ProbedHealthType, _ isFirstCall: Bool) async -> Void) {
        for type in ProbedHealthType.allCases {
            let isFirstCall = FirstCallFlag()
            let query = HKObserverQuery(sampleType: type.sampleType, predicate: nil) { _, completion, error in
                let finish = UncheckedCompletion(call: completion)
                let isFirst = isFirstCall.consume()
                Task {
                    if error == nil { await onChange(type, isFirst) }
                    finish.call()
                }
            }
            store.execute(query)
        }
    }

    /// Returns the types that HealthKit refused, with the reason.
    public func enableBackgroundDelivery() async -> [String] {
        var failures: [String] = []
        for type in ProbedHealthType.allCases {
            do {
                try await store.enableBackgroundDelivery(for: type.sampleType, frequency: .immediate)
            } catch {
                failures.append("\(type.rawValue): \(error.probeDescription)")
            }
        }
        return failures
    }

    public func disableBackgroundDelivery() async {
        try? await store.disableAllBackgroundDelivery()
    }
}

private final class FirstCallFlag: Sendable {
    private let value = Mutex(true)

    /// `true` exactly once.
    func consume() -> Bool {
        value.withLock { isFirst in
            defer { isFirst = false }
            return isFirst
        }
    }
}

/// HealthKit's completion handler is not marked Sendable, but it is documented to be called from any queue.
private struct UncheckedCompletion: @unchecked Sendable {
    let call: HKObserverQueryCompletionHandler
}
#endif
