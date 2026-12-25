import CoupleKit
import Foundation
import Observation
import WatchKit

/// Holds a long request again and again, and watches how a streamed answer arrives.
@MainActor
@Observable
final class PollingProbe {
    static let repetitions = 20

    private(set) var isPolling = false
    private(set) var completed = 0
    private(set) var failures = 0
    private(set) var lastDuration: TimeInterval?

    private(set) var isStreaming = false
    private(set) var chunks = 0
    private(set) var longestChunkGap: TimeInterval = 0

    private let network = NetworkProbe()
    private var task: Task<Void, Never>?

    init() {}

    /// A measurement in progress for demo mode.
    init(sampleCompleted: Int) {
        isPolling = true
        completed = sampleCompleted
        failures = 1
        lastDuration = 25.1
        chunks = 5
        longestChunkGap = 1.2
    }

    var isBusy: Bool { isPolling || isStreaming }

    func stop() {
        task?.cancel()
    }

    // MARK: Long poll

    func startPolling(_ settings: ProbeNetworkSettings) {
        guard !isBusy, let health = settings.url(for: settings.healthPath), let poll = settings.url(for: settings.pollPath)
        else { return }
        isPolling = true
        completed = 0
        failures = 0
        task = Task {
            log("poll start repetitions=\(Self.repetitions)")
            for number in 1...Self.repetitions {
                let quick = await network.get(health)
                log("healthz=\(number) \(quick.logText) app=\(WKApplication.shared().stateName)")
                if Task.isCancelled { break }
                let long = await network.get(poll)
                log("poll=\(number) \(long.logText) app=\(WKApplication.shared().stateName)")
                if Task.isCancelled { break }
                completed = number
                lastDuration = long.seconds
                if !long.isSuccess { failures += 1 }
            }
            log("poll end completed=\(completed) failures=\(failures)")
            isPolling = false
        }
    }

    // MARK: Stream

    func startStream(_ settings: ProbeNetworkSettings) {
        guard !isBusy, let url = settings.url(for: settings.streamPath) else { return }
        isStreaming = true
        chunks = 0
        longestChunkGap = 0
        task = Task {
            var previous: TimeInterval?
            for await event in network.stream(url) {
                switch event {
                case .response(let status, let seconds):
                    log("stream status=\(status) seconds=\(seconds.probeSeconds)")
                case .chunk(let bytes, let seconds):
                    chunks += 1
                    if let previous { longestChunkGap = max(longestChunkGap, seconds - previous) }
                    previous = seconds
                    log("stream chunk=\(chunks) bytes=\(bytes) seconds=\(seconds.probeSeconds)")
                case .finished(let failure, let seconds):
                    log("stream end seconds=\(seconds.probeSeconds) error=\(failure ?? "-")")
                }
            }
            isStreaming = false
        }
    }

    private func log(_ message: String) {
        ProbeLog.shared.write(.network, message)
    }
}
