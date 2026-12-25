import Foundation

/// Something that a person can switch on or off for the partner.
///
/// A name that is not in `all` comes from a newer version. It is kept, so an older app never moves a switch that it
/// does not know.
public struct SharingItem: RawRepresentable, Codable, Sendable, Hashable {
    /// The name on the wire.
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ item: HealthItem) {
        rawValue = item.rawValue
    }

    public static let heartRate = SharingItem(.heartRate)
    public static let restingHeartRate = SharingItem(.restingHeartRate)
    public static let heartRateVariability = SharingItem(.heartRateVariability)
    public static let sleep = SharingItem(.sleep)
    public static let steps = SharingItem(.steps)
    public static let rings = SharingItem(.rings)
    public static let bloodOxygen = SharingItem(.bloodOxygen)
    public static let respiratoryRate = SharingItem(.respiratoryRate)
    public static let temperature = SharingItem(.temperature)
    public static let noise = SharingItem(.noise)
    public static let daylight = SharingItem(.daylight)
    /// Messages about unusual health values (`EventBody.alert`).
    public static let alert = SharingItem(rawValue: "alert")
    /// The place, and also the message about an arrival (`EventBody.arrive`).
    public static let location = SharingItem(rawValue: "location")
    public static let cycle = SharingItem(rawValue: "cycle")

    /// Every item that this version knows, in the order of the protocol.
    public static let all: [SharingItem] = [
        heartRate, restingHeartRate, heartRateVariability, sleep, steps, rings, bloodOxygen, respiratoryRate,
        temperature, noise, daylight, alert, location, cycle,
    ]

    /// nil for an item that is not a part of `health` and `trend`.
    public var healthItem: HealthItem? { HealthItem(rawValue: rawValue) }
}

/// `settings`: what a person shares. Everything that is not listed is switched off, and at first nothing is listed.
///
/// Only the own devices can read it. Change it with `SyncEngine.setSharing(_:of:)`.
public struct SharingSettings: Codable, Sendable, Hashable {
    public var items: Set<SharingItem>

    public init(_ items: Set<SharingItem> = []) {
        self.items = items
    }

    /// The items for `HealthSnapshot` and `HealthTrend`.
    public var healthItems: Set<HealthItem> { Set(items.compactMap(\.healthItem)) }

    private enum CodingKeys: String, CodingKey {
        case items = "share"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = Set(try container.decodeIfPresent(Readable<SharingItem>.self, forKey: .items)?.elements ?? [])
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let known = SharingItem.all.filter { items.contains($0) }
        let others = items.subtracting(SharingItem.all).sorted { $0.rawValue < $1.rawValue }
        try container.encode(known + others, forKey: .items)
    }
}

/// Switches that were moved on this device and that the server has not heard of yet.
///
/// These wait for the network, and not the complete settings: the other own device may have changed something in the
/// meantime, which must not be undone.
struct SharingChange: Codable, Sendable, Hashable {
    private(set) var on: Set<SharingItem> = []
    private(set) var off: Set<SharingItem> = []

    init() {}

    mutating func turn(_ isOn: Bool, _ items: Set<SharingItem>) {
        if isOn {
            on.formUnion(items)
            off.subtract(items)
        } else {
            off.formUnion(items)
            on.subtract(items)
        }
    }

    /// The settings after this change.
    ///
    /// - Parameter isOutdated: They were changed later than this on another device. The change can then only switch
    ///   things off, so that nothing is ever shared against the latest decision.
    func applied(to settings: SharingSettings, isOutdated: Bool = false) -> SharingSettings {
        SharingSettings((isOutdated ? settings.items : settings.items.union(on)).subtracting(off))
    }
}
