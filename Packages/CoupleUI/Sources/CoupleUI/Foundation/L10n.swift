import Foundation

/// Texts of the package. They live in Resources/Localizable.xcstrings with Traditional Chinese (Taiwan) as the source
/// language. The key of an entry is the text itself, so a missing entry still shows the right words.
package enum L10n {
    static let bundle = Bundle.module
    static let locale = Locale(identifier: "zh-Hant-TW")

    static func text(_ text: String.LocalizationValue) -> String {
        String(localized: text, bundle: bundle, locale: locale)
    }

    /// Name of a sleep value together with its duration, for example in a corner of the partner page.
    package static func sleep(_ duration: String, isShort: Bool) -> String {
        isShort ? text("睡 \(duration)") : text("睡眠 \(duration)")
    }

    /// What VoiceOver reads for one health value: "心率 72，3 分鐘前".
    static func measurement(_ name: String, value: String, time: String) -> String {
        text("\(name) \(value)，\(time)")
    }

    /// Title of the page with today's numbers.
    package static func today(_ name: String) -> String {
        text("\(name)今天")
    }
}
