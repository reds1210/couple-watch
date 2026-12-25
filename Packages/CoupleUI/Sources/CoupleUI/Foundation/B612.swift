import CoreText
import SwiftUI

/// The two bundled faces of B612 (SIL Open Font License 1.1, see Resources/Fonts/OFL.txt). The raw value is the
/// PostScript name and the file name. B612 has no Chinese glyphs, so Chinese text falls back to the system font.
public enum B612: String, Sendable, CaseIterable {
    case regular = "B612-Regular"
    case bold = "B612-Bold"

    /// Makes the faces available to this process. It runs once, and every `Font.b612` calls it, so neither the app nor a
    /// widget extension has to remember it.
    @discardableResult
    public static func register() -> Bool { isRegistered }

    private static let isRegistered: Bool = {
        // Not `allSatisfy`, which would skip the second face if the first one failed.
        let results = allCases.map { $0.registerFile() }
        return !results.contains(false)
    }()

    private func registerFile() -> Bool {
        guard let url = Bundle.module.url(forResource: rawValue, withExtension: "ttf") else {
            assertionFailure("\(rawValue).ttf is missing from the resource bundle")
            return false
        }
        var error: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { return true }
        guard let error = error?.takeRetainedValue() else { return false }
        return CFErrorGetCode(error) == CTFontManagerError.alreadyRegistered.rawValue
    }
}

extension Font {
    /// B612 that follows the reader's text size.
    public static func b612(_ face: B612, size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
        B612.register()
        return .custom(face.rawValue, size: size, relativeTo: textStyle)
    }

    /// B612 at a size that is part of a drawing, such as the numbers of a dial.
    public static func b612(_ face: B612, fixedSize: CGFloat) -> Font {
        B612.register()
        return .custom(face.rawValue, fixedSize: fixedSize)
    }
}
