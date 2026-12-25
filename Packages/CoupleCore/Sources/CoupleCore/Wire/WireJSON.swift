import Foundation

enum WireJSON {
    static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        try JSONDecoder().decode(type, from: data)
    }
}

/// Reads a list and leaves out the entries this version cannot read, instead of failing as a whole.
struct Readable<Element: Decodable>: Decodable {
    let elements: [Element]

    private struct Attempt: Decodable {
        let element: Element?

        init(from decoder: any Decoder) {
            element = try? Element(from: decoder)
        }
    }

    init(from decoder: any Decoder) throws {
        elements = try decoder.singleValueContainer().decode([Attempt].self).compactMap(\.element)
    }
}

extension Readable: Sendable where Element: Sendable {}

extension SingleValueDecodingContainer {
    /// JavaScript has one number type, so an integer may arrive as `72.0` or `71.6`.
    func decodeWholeNumber() throws -> Int64 {
        if let value = try? decode(Int64.self) { return value }
        let value = try decode(Double.self)
        guard let whole = Int64(exactly: value.rounded()) else {
            throw DecodingError.dataCorruptedError(in: self, debugDescription: "Number out of range")
        }
        return whole
    }
}

/// A whole number that also accepts the spellings of `decodeWholeNumber()`.
struct WholeNumber: Codable, Sendable, Hashable {
    let value: Int64

    init(_ value: Int64) {
        self.value = value
    }

    init(from decoder: any Decoder) throws {
        value = try decoder.singleValueContainer().decodeWholeNumber()
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

extension KeyedDecodingContainer {
    /// A whole number moved into `range` when it lies outside.
    func decodeWholeNumber(forKey key: Key, in range: ClosedRange<Int>) throws -> Int {
        let value = try decode(WholeNumber.self, forKey: key).value
        return Int(min(max(value, Int64(range.lowerBound)), Int64(range.upperBound)))
    }

    func decodeWholeNumberIfPresent(forKey key: Key, in range: ClosedRange<Int>) throws -> Int? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        return try decodeWholeNumber(forKey: key, in: range)
    }
}
