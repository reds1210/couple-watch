import SwiftUI

/// Colour tokens of docs/design.md, section 2. The app has a single look and does not follow light mode.
public enum Palette {
    /// Background of every screen, and text on a primary button.
    public static let dial = Color(hex: 0x0A2F3C)
    /// Secondary buttons, list rows and cards.
    public static let card = Color(hex: 0x0F3D4C)
    /// Face of small dials and sunken areas.
    public static let deep = Color(hex: 0x06222C)
    /// Grid lines, separators and the empty part of a bar.
    public static let line = Color(hex: 0x24505F)
    /// Main text, my hand and primary buttons.
    public static let cream = Color(hex: 0xF4EBD3)
    /// Secondary text and small ticks.
    public static let mist = Color(hex: 0x9DBBC5)
    /// The partner's hand and dots. Never used for text.
    public static let partner = Color(hex: 0xF0442E)
    /// Sleep and rest, nothing else.
    public static let rest = Color(hex: 0x45ADDE)
    /// Text and buttons on the red alert screen.
    public static let ink = Color(hex: 0x041A22)
    /// Only for the text of the button that unpairs and deletes everything.
    public static let danger = Color(hex: 0xFF9C88)

    static let restREM = Color(hex: 0x9AD3EE)
    static let restDeep = Color(hex: 0x2A86B5)
}

/// Sleep stages in the order of their rings on the sleep dial, from the outside to the centre.
public enum SleepStage: Sendable, CaseIterable {
    case awake, rem, core, deep

    public var color: Color {
        switch self {
        case .awake: Palette.cream
        case .rem: Palette.restREM
        case .core: Palette.rest
        case .deep: Palette.restDeep
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
