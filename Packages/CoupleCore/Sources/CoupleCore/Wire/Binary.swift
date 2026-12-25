import Foundation

/// Base64url without padding, the only text form for binary data on the wire.
public enum Base64URL {
    private static let symbols = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)

    /// Encodes without `=` padding.
    public static func encode(_ bytes: some Sequence<UInt8>) -> String {
        var output: [UInt8] = []
        output.reserveCapacity(bytes.underestimatedCount / 3 * 4 + 4)
        var buffer: UInt32 = 0
        var pendingBits: UInt32 = 0
        for byte in bytes {
            buffer = (buffer << 8) | UInt32(byte)
            pendingBits += 8
            while pendingBits >= 6 {
                pendingBits -= 6
                output.append(symbols[Int((buffer >> pendingBits) & 0x3F)])
            }
        }
        if pendingBits > 0 {
            output.append(symbols[Int((buffer << (6 - pendingBits)) & 0x3F)])
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// Strict decoding. Returns nil for padding, foreign characters, impossible lengths and
    /// non-canonical endings, so that every byte string has exactly one accepted spelling.
    public static func decode(_ text: String) -> Data? {
        var output = Data()
        output.reserveCapacity(text.utf8.count / 4 * 3 + 3)
        var buffer: UInt32 = 0
        var pendingBits: UInt32 = 0
        for symbol in text.utf8 {
            guard let value = value(of: symbol) else { return nil }
            buffer = (buffer << 6) | value
            pendingBits += 6
            if pendingBits >= 8 {
                pendingBits -= 8
                output.append(UInt8(truncatingIfNeeded: buffer >> pendingBits))
            }
        }
        guard pendingBits < 6, buffer & ((1 << pendingBits) - 1) == 0 else { return nil }
        return output
    }

    private static func value(of symbol: UInt8) -> UInt32? {
        switch symbol {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"): return UInt32(symbol - UInt8(ascii: "A"))
        case UInt8(ascii: "a")...UInt8(ascii: "z"): return UInt32(symbol - UInt8(ascii: "a")) + 26
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return UInt32(symbol - UInt8(ascii: "0")) + 52
        case UInt8(ascii: "-"): return 62
        case UInt8(ascii: "_"): return 63
        default: return nil
        }
    }
}

/// Hexadecimal text, used for push tokens and test vectors.
public enum Hex {
    private static let symbols = Array("0123456789abcdef".utf8)

    /// Encodes in lowercase.
    public static func encode(_ bytes: some Sequence<UInt8>) -> String {
        var output: [UInt8] = []
        output.reserveCapacity(bytes.underestimatedCount * 2)
        for byte in bytes {
            output.append(symbols[Int(byte >> 4)])
            output.append(symbols[Int(byte & 0x0F)])
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// Accepts both cases. Returns nil for an odd length or any other character.
    public static func decode(_ text: String) -> Data? {
        guard text.utf8.count.isMultiple(of: 2) else { return nil }
        var output = Data()
        output.reserveCapacity(text.utf8.count / 2)
        var upperHalf: UInt8?
        for symbol in text.utf8 {
            guard let value = value(of: symbol) else { return nil }
            if let upper = upperHalf {
                output.append((upper << 4) | value)
                upperHalf = nil
            } else {
                upperHalf = value
            }
        }
        return output
    }

    private static func value(of symbol: UInt8) -> UInt8? {
        switch symbol {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return symbol - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return symbol - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return symbol - UInt8(ascii: "A") + 10
        default: return nil
        }
    }
}
