import Foundation

/// The push tokens one device can have. `docs/protocol.md` section 6 says what each one is used for.
public enum PushTokenKind: String, CaseIterable, Sendable {
    case alert
    case widgets
    case location
}

/// Keeps the current push tokens in the app group, because the widget extension receives its own token.
/// Tokens are never written to a log.
public enum PushTokenStore {
    public static func save(_ token: Data?, for kind: PushTokenKind) {
        defaults?.set(token.map(hexString), forKey: key(kind))
    }

    /// Lower-case hexadecimal, the form APNs expects.
    public static func token(for kind: PushTokenKind) -> String? {
        defaults?.string(forKey: key(kind))
    }

    public static func all() -> [PushTokenKind: String] {
        var tokens: [PushTokenKind: String] = [:]
        for kind in PushTokenKind.allCases {
            tokens[kind] = token(for: kind)
        }
        return tokens
    }

    static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    private static func key(_ kind: PushTokenKind) -> String {
        "pushToken.\(kind.rawValue)"
    }

    private static var defaults: UserDefaults? {
        AppIdentifiers.appGroup.flatMap(UserDefaults.init(suiteName:))
    }
}
