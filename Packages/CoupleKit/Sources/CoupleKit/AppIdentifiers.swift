import Foundation

/// Identifiers that depend on the bundle identifier. They come from Info.plist, where the build fills them in,
/// so that no identifier is hard-coded in Swift.
public enum AppIdentifiers {
    /// App group shared by an app and its extensions on the same device.
    public static let appGroup = infoValue("CoupleAppGroup")

    /// Keychain access group including the team prefix. The prefix is empty in unsigned builds.
    public static let keychainGroup = infoValue("CoupleKeychainGroup")

    private static func infoValue(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else {
            return nil
        }
        return value
    }
}
