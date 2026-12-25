import Foundation

/// Hands values to any number of independent streams, and keeps them while nobody listens.
///
/// It exists because a single `AsyncStream` ends for good as soon as the task that reads it is cancelled,
/// which happens every time a view disappears.
struct Broadcaster<Element: Sendable>: Sendable {
    private var listeners: [Int: AsyncStream<Element>.Continuation] = [:]
    private var nextID = 0
    private var undelivered: [Element] = []

    /// Creates a stream that begins with `first` and everything that was kept.
    /// The owner must call `remove(_:)` with the number that `onEnd` reports.
    mutating func makeStream(
        startingWith first: Element, onEnd: @escaping @Sendable (Int) -> Void
    ) -> AsyncStream<Element> {
        let (stream, continuation) = AsyncStream.makeStream(of: Element.self)
        let id = nextID
        nextID += 1
        continuation.onTermination = { _ in onEnd(id) }
        continuation.yield(first)
        for element in undelivered { continuation.yield(element) }
        undelivered = []
        listeners[id] = continuation
        return stream
    }

    mutating func remove(_ id: Int) {
        listeners[id] = nil
    }

    /// - Parameter isKept: Whether the next listener should get the value when there is none right now.
    mutating func send(_ element: Element, isKept: Bool = true) {
        if listeners.isEmpty, isKept { undelivered.append(element) }
        for listener in listeners.values { listener.yield(element) }
    }

    func finish() {
        for listener in listeners.values { listener.finish() }
    }
}
