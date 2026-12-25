import SwiftUI

/// Text styles of docs/design.md, section 3. Sizes are the ones at the standard text size; larger settings scale them.
public enum TypeStyle: Sendable, CaseIterable {
    /// The main number in the middle of a dial.
    case dialNumber
    /// The main number of the heart page.
    case heartNumber
    /// Page title. On the watch it shares a line with the system clock.
    case title
    /// Body text and buttons.
    case body
    /// Short bold text: units, corners, names of table rows.
    case label
    /// Numbers in a table.
    case tableValue
    /// Everything that explains something else, such as times.
    case secondary
    /// Smallest text: axis labels and the times in a table.
    case footnote

    /// Point size at the standard text size.
    public func size(on metrics: ScreenMetrics) -> CGFloat {
        switch metrics.family {
        case .watch:
            let size: CGFloat = switch self {
            case .dialNumber: metrics.value(39, 43)
            case .heartNumber: 62
            case .title: metrics.value(14, 15)
            case .body: 15
            case .label: metrics.value(12, 13)
            case .tableValue: metrics.value(16, 16.5)
            case .secondary: 12
            case .footnote: metrics.value(11, 11.5)
            }
            return max(size, 11)
        case .phone:
            let size: CGFloat = switch self {
            case .dialNumber, .heartNumber: metrics.value(61, 76)
            case .title: 34
            case .body: metrics.value(17, 18)
            case .label: metrics.value(14, 15)
            case .tableValue: 24
            case .secondary: metrics.value(14, 15)
            case .footnote: 12
            }
            return max(size, 12)
        }
    }

    public func font(on metrics: ScreenMetrics) -> Font {
        let font = Font.b612(face, size: size(on: metrics), relativeTo: textStyle)
        return self == .tableValue ? font.monospacedDigit() : font
    }

    var face: B612 {
        switch self {
        case .secondary, .footnote: .regular
        case .dialNumber, .heartNumber, .title, .body, .label, .tableValue: .bold
        }
    }

    /// The system style whose growth this style follows.
    private var textStyle: Font.TextStyle {
        switch self {
        case .dialNumber, .heartNumber: .largeTitle
        case .title: .title3
        case .body, .tableValue: .body
        case .label, .secondary: .caption
        case .footnote: .caption2
        }
    }
}

extension View {
    /// Sets the font for this device. The colour is set separately with `foregroundStyle`.
    public func typeStyle(_ style: TypeStyle) -> some View {
        modifier(TypeStyleModifier(style: style))
    }
}

private struct TypeStyleModifier: ViewModifier {
    @Environment(\.screenMetrics) private var metrics
    let style: TypeStyle

    func body(content: Content) -> some View {
        content.font(style.font(on: metrics))
    }
}
