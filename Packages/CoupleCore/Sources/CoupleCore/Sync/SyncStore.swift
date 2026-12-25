import Foundation

/// How far this device has read.
public struct SyncPosition: Codable, Sendable, Hashable {
    /// The pair the numbers belong to. The numbers of another pair mean nothing.
    public let coupleId: String
    /// The last entry of the event log that was handled.
    public var seq: Int64
    /// The last state revision that was fetched.
    public var stateRev: Int64

    public init(coupleId: String, seq: Int64 = 0, stateRev: Int64 = 0) {
        self.coupleId = coupleId
        self.seq = seq
        self.stateRev = stateRev
    }

    /// The position to store when `old` is stored already: it never goes backwards within the same pair.
    public func merged(with old: SyncPosition?) -> SyncPosition {
        guard let old, old.coupleId == coupleId else { return self }
        return SyncPosition(
            coupleId: coupleId, seq: max(seq, old.seq), stateRev: max(stateRev, old.stateRev))
    }
}

/// Something that still has to be sent. The content is already encrypted.
public struct OutboxItem: Codable, Sendable, Hashable, Identifiable {
    /// The times are on the clock of this device. They become server time when the item is sent.
    public enum Content: Codable, Sendable, Hashable {
        case event(notify: NotifyKind, box: String)
        /// The box contains the complete value. What is switched off is left out when it is sent.
        case putState(slot: Slot, writtenAt: Timestamp, box: String)
        case deleteState(slot: Slot, writtenAt: Timestamp)
        /// The box contains the switches that were moved, not the complete settings.
        case changeSharing(writtenAt: Timestamp, box: String)
    }

    /// The event id, or `state-{slot}`: a newer value of a slot replaces the one that is still waiting.
    public let id: String
    /// Items are sent in this order. It is unique within an outbox.
    public let order: Int64
    /// The epoch of the key that sealed the content.
    public var epoch: Int
    public var content: Content
    /// After this time on the device clock the item is no longer worth sending.
    public var expiresAt: Timestamp?

    public init(id: String, order: Int64, epoch: Int, content: Content, expiresAt: Timestamp? = nil) {
        self.id = id
        self.order = order
        self.epoch = epoch
        self.content = content
        self.expiresAt = expiresAt
    }

    static func id(for slot: Slot) -> String { "state-\(slot.rawValue)" }

    var isEvent: Bool {
        if case .event = content { return true }
        return false
    }
}

/// Where `SyncEngine` keeps what must survive a restart: the position, the outbox and the last state values.
/// Everything except the position is ciphertext.
///
/// Use `FileSyncStore` unless there is a reason not to.
public protocol SyncStore: Sendable {
    /// nil when nothing was ever saved.
    func loadPosition() async throws -> SyncPosition?
    /// Must not go backwards: store `position.merged(with:)` the stored one.
    func savePosition(_ position: SyncPosition) async throws

    /// The waiting items in any order.
    func loadOutbox() async throws -> [OutboxItem]
    /// Adds the item, or replaces the one with the same `id`.
    func saveOutboxItem(_ item: OutboxItem) async throws
    /// Removes the item, unless the stored one with this `id` has another `order` and is therefore newer.
    func removeOutboxItem(_ item: OutboxItem) async throws

    /// The last known values of both people.
    func loadStates() async throws -> [SealedState]
    /// Replaces the values with the same sender and slot, and drops the ones that were deleted.
    func saveStates(_ states: [SealedState]) async throws

    /// Forgets everything, because the pair no longer exists.
    func removeAll() async throws
}

/// Keeps everything in memory. For tests and previews.
public actor MemorySyncStore: SyncStore {
    private var position: SyncPosition?
    private var outbox: [String: OutboxItem] = [:]
    private var states: [String: SealedState] = [:]

    public init(position: SyncPosition? = nil, outbox: [OutboxItem] = []) {
        self.position = position
        self.outbox = Dictionary(outbox.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
    }

    public func loadPosition() -> SyncPosition? { position }

    public func savePosition(_ position: SyncPosition) {
        self.position = position.merged(with: self.position)
    }

    public func loadOutbox() -> [OutboxItem] { Array(outbox.values) }

    public func saveOutboxItem(_ item: OutboxItem) {
        outbox[item.id] = item
    }

    public func removeOutboxItem(_ item: OutboxItem) {
        if outbox[item.id]?.order == item.order { outbox[item.id] = nil }
    }

    public func loadStates() -> [SealedState] { Array(states.values) }

    public func saveStates(_ changes: [SealedState]) {
        for state in changes { states[state.storageKey] = state.isDeleted ? nil : state }
    }

    public func removeAll() {
        position = nil
        outbox = [:]
        states = [:]
    }
}

/// Keeps everything as small files in one folder, for example in the container of an app group.
///
/// Each item has its own file, so that sending a touch never rewrites a waiting drawing. A damaged file is
/// skipped and never stops the app. The files are encrypted, but they contain health values, so the folder belongs
/// inside a directory that is excluded from backups.
public actor FileSyncStore: SyncStore {
    private let folder: URL

    /// The folder is created when something is saved. Do not put anything else into it.
    public init(folder: URL) {
        self.folder = folder
    }

    private var positionFile: URL { folder.appendingPathComponent("position.json") }
    private var outboxFolder: URL { folder.appendingPathComponent("outbox", isDirectory: true) }
    private var stateFolder: URL { folder.appendingPathComponent("state", isDirectory: true) }

    public func loadPosition() throws -> SyncPosition? {
        guard FileManager.default.fileExists(atPath: positionFile.path) else { return nil }
        return try WireJSON.decode(SyncPosition.self, from: Data(contentsOf: positionFile))
    }

    public func savePosition(_ position: SyncPosition) throws {
        let stored = read(SyncPosition.self, from: positionFile)
        try write(position.merged(with: stored), to: positionFile, in: folder)
    }

    public func loadOutbox() -> [OutboxItem] {
        readAll(OutboxItem.self, in: outboxFolder)
    }

    public func saveOutboxItem(_ item: OutboxItem) throws {
        try write(item, to: outboxFile(item.id), in: outboxFolder)
    }

    public func removeOutboxItem(_ item: OutboxItem) throws {
        let file = outboxFile(item.id)
        guard let stored = read(OutboxItem.self, from: file), stored.order == item.order else { return }
        do {
            try FileManager.default.removeItem(at: file)
        } catch {
            // Another process may have sent the same item and was faster.
            if FileManager.default.fileExists(atPath: file.path) { throw error }
        }
    }

    public func loadStates() -> [SealedState] {
        readAll(SealedState.self, in: stateFolder)
    }

    public func saveStates(_ states: [SealedState]) throws {
        for state in states {
            let file = stateFolder.appendingPathComponent("\(state.storageKey).json")
            if !state.isDeleted {
                try write(state, to: file, in: stateFolder)
            } else if FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
        }
    }

    public func removeAll() throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    private func outboxFile(_ id: String) -> URL {
        // An event id is a UUID, but a file name must stay safe whatever the caller passes.
        let isSafe = !id.isEmpty && id.utf8.count <= 64
            && id.utf8.allSatisfy { $0 == UInt8(ascii: "-") || $0.isASCIILetterOrDigit }
        let name = isSafe ? id : "x" + SecretHash.of(Data(id.utf8))
        return outboxFolder.appendingPathComponent("\(name).json")
    }

    private func readAll<Value: Decodable>(_ type: Value.Type, in folder: URL) -> [Value] {
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (files ?? []).filter { $0.pathExtension == "json" }.compactMap { read(type, from: $0) }
    }

    private func read<Value: Decodable>(_ type: Value.Type, from file: URL) -> Value? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? WireJSON.decode(type, from: data)
    }

    private func write(_ value: some Encodable, to file: URL, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try WireJSON.encode(value).write(to: file, options: .atomic)
    }
}

extension SealedState {
    /// `shared` exists once for both people, every other slot once per person.
    static func storageKey(_ slot: Slot, _ member: Member) -> String {
        slot == .shared ? slot.rawValue : "\(member.rawValue)-\(slot.rawValue)"
    }

    var storageKey: String { Self.storageKey(slot, sender) }
}

extension UInt8 {
    fileprivate var isASCIILetterOrDigit: Bool {
        switch self {
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "z"),
            UInt8(ascii: "A")...UInt8(ascii: "Z"):
            return true
        default:
            return false
        }
    }
}
