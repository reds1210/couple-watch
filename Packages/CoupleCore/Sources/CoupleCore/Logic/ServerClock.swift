import Foundation

/// Estimates the time on the server from answers that contain it.
///
/// The server read its clock at some moment between sending and receiving, so half the round trip is the largest
/// possible error. A quick answer therefore replaces an older, slower one. The answer to a long poll is far less
/// exact and only counts while there is nothing better.
public struct ServerClock: Sendable, Hashable {
    private struct Sample: Sendable, Hashable {
        let offset: Milliseconds
        let error: Milliseconds
        let receivedAt: Timestamp

        /// The largest possible error at another time. Clocks drift apart by less than 0.1 ms per second.
        func error(at time: Timestamp) -> Milliseconds { error + abs(time - receivedAt) / 10_000 }
    }

    private var best: Sample?

    public init() {}

    /// True as soon as one answer was recorded.
    public var isKnown: Bool { best != nil }

    /// Server time minus device time. 0 while unknown.
    public var offset: Milliseconds { best?.offset ?? 0 }

    /// The largest possible error of `offset` when it was measured. nil while unknown.
    public var uncertainty: Milliseconds? { best?.error }

    /// Takes over one answer.
    ///
    /// - Parameters:
    ///   - sent: The device time before the request was sent.
    ///   - received: The device time after the answer had arrived.
    ///   - serverTime: The `now` in the answer.
    public mutating func record(sent: Timestamp, received: Timestamp, serverTime: Timestamp) {
        // Otherwise the device clock was set back during the request.
        guard received >= sent else { return }
        let roundTrip = received - sent
        let sample = Sample(
            offset: serverTime - (sent + roundTrip / 2), error: (roundTrip + 1) / 2, receivedAt: received)
        guard let best else {
            self.best = sample
            return
        }
        let error = best.error(at: received)
        // When both cannot be true, the clock of the device was changed in between.
        let isContradiction = abs(sample.offset - best.offset) > sample.error + error + 1_000
        if isContradiction || sample.error <= error { self.best = sample }
    }

    /// The server time at a moment on the device clock.
    public func serverTime(at deviceTime: Timestamp) -> Timestamp { deviceTime + offset }

    /// The server time at a moment on the device clock, if the estimate is as wrong as it can be: the server clock
    /// did not show more than this.
    public func latestServerTime(at deviceTime: Timestamp) -> Timestamp {
        serverTime(at: deviceTime) + (best?.error(at: deviceTime) ?? 0)
    }

    /// The moment on the device clock at which the server has this time.
    public func deviceTime(at serverTime: Timestamp) -> Timestamp { serverTime - offset }
}
