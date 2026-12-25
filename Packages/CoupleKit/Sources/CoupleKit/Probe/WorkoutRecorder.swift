#if os(watchOS)
import HealthKit

/// One workout session for the probe. HealthKit calls its delegates on a background queue, so everything that
/// happens is passed on as events. Heart rate values are never read, only the times of the samples.
public final class WorkoutRecorder: NSObject, Sendable {
    public enum Event: Sendable {
        /// `measuredAt` is the end of the newest sample, which can be older than the moment of arrival.
        case heartRate(arrivedAt: Date, measuredAt: Date?)
        case stateChanged(HKWorkoutSessionState)
        case failed(String)
    }

    public let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private let session: HKWorkoutSession
    private let builder: HKLiveWorkoutBuilder

    public init(health: HealthProbe, activity: HKWorkoutActivityType) throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activity
        configuration.locationType = .indoor
        session = try HKWorkoutSession(healthStore: health.store, configuration: configuration)
        builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: health.store, workoutConfiguration: configuration)
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        events = stream
        self.continuation = continuation
        super.init()
        session.delegate = self
        builder.delegate = self
    }

    public func start(at date: Date = .now) async throws {
        session.startActivity(with: date)
        try await builder.beginCollection(at: date)
    }

    /// The session reports `.stopped` when its last data has arrived.
    public func stop(at date: Date = .now) {
        session.stopActivity(with: date)
    }

    /// Call after `.stopped`, then `finish(saving:)`.
    public func endCollection(at date: Date = .now) async throws {
        try await builder.endCollection(at: date)
    }

    public func finish(saving: Bool) async throws {
        defer { close() }
        if saving {
            _ = try await builder.finishWorkout()
        } else {
            builder.discardWorkout()
        }
    }

    /// Gives up on a session that no longer delivers values.
    public func abandon() {
        builder.discardWorkout()
        close()
    }

    private func close() {
        session.end()
        continuation.finish()
    }
}

extension WorkoutRecorder: HKWorkoutSessionDelegate {
    public func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        continuation.yield(.stateChanged(toState))
    }

    public func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        continuation.yield(.failed(error.probeDescription))
    }
}

extension WorkoutRecorder: HKLiveWorkoutBuilderDelegate {
    public func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        let heartRate = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartRate) else { return }
        let measuredAt = workoutBuilder.statistics(for: heartRate)?.mostRecentQuantityDateInterval()?.end
        continuation.yield(.heartRate(arrivedAt: .now, measuredAt: measuredAt))
    }

    public func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

extension HKWorkoutSessionState {
    public var probeName: String {
        switch self {
        case .notStarted: "notStarted"
        case .running: "running"
        case .ended: "ended"
        case .paused: "paused"
        case .prepared: "prepared"
        case .stopped: "stopped"
        @unknown default: "unknown\(rawValue)"
        }
    }
}
#endif
