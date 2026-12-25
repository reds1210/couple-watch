import Foundation

/// Decides how long the server may hold the next poll.
///
/// - After a start or a failure it asks once without waiting. That shows quickly whether the server can be reached.
/// - Some networks cut connections that stay silent. When several long polls in a row fail although the quick
///   request after each of them works, it changes to short polls.
/// - From time to time it tries a long poll again, less often after every attempt that fails.
public struct PollPolicy: Sendable, Hashable {
    public enum Mode: Sendable, Hashable {
        case long, short
    }

    /// Seconds. The protocol allows at most 25 for events and suggests 20 for live sessions.
    public let longWait: Int
    /// Seconds.
    public let shortWait: Int
    /// Long polls that may fail in a row before short polls take over.
    public let failuresBeforeShort: Int
    /// Short polls before the first new attempt with a long one.
    public let shortPollsBeforeRetry: Int

    public private(set) var mode = Mode.long
    private var isProbing = true
    private var longPollJustFailed = false
    private var longFailures = 0
    private var shortPolls = 0
    private var shortPollsNeeded: Int

    public init(
        longWait: Int = 25, shortWait: Int = 3, failuresBeforeShort: Int = 3, shortPollsBeforeRetry: Int = 40
    ) {
        self.longWait = longWait
        self.shortWait = shortWait
        self.failuresBeforeShort = failuresBeforeShort
        self.shortPollsBeforeRetry = shortPollsBeforeRetry
        shortPollsNeeded = shortPollsBeforeRetry
    }

    /// The `wait` of the next request in seconds.
    public var nextWait: Int {
        if isProbing { return 0 }
        if mode == .long || shortPolls >= shortPollsNeeded { return longWait }
        return shortWait
    }

    /// Call it after an answer to a request with `wait`, which took `elapsed`.
    public mutating func succeeded(wait: Int, elapsed: Duration) {
        if isProbing {
            isProbing = false
            // The network works, so the failure before was about the long wait.
            if longPollJustFailed {
                longFailures += 1
                if mode == .long, longFailures >= failuresBeforeShort {
                    mode = .short
                    shortPolls = 0
                }
            }
            longPollJustFailed = false
        } else if wait == longWait {
            // An answer that came early because of news proves nothing about long silences.
            guard elapsed >= .seconds(longWait) / 2 else { return }
            mode = .long
            longFailures = 0
            shortPolls = 0
            shortPollsNeeded = shortPollsBeforeRetry
        } else {
            shortPolls += 1
        }
    }

    /// Call it when a request with `wait` got no usable answer.
    public mutating func failed(wait: Int) {
        // When even the quick request fails, there is no network at all, which says nothing about long polls.
        longPollJustFailed = !isProbing && wait == longWait
        isProbing = true
        if longPollJustFailed, mode == .short {
            shortPolls = 0
            shortPollsNeeded = min(shortPollsNeeded * 2, shortPollsBeforeRetry * 16)
        }
    }

    /// Asks without waiting the next time, for example because the app came back to the foreground.
    public mutating func probe() {
        isProbing = true
        longPollJustFailed = false
    }
}
