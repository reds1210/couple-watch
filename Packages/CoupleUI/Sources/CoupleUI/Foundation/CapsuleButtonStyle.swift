import SwiftUI

/// The filled capsule button of the design. It replaces the system button look completely, so it is the same everywhere.
/// The button takes all the width it is offered; limit it with a frame, or use `fixedSize()` to fit its text.
public struct CapsuleButtonStyle: ButtonStyle {
    public enum Kind: Sendable, CaseIterable {
        /// The main action of a screen.
        case primary
        /// Any other action.
        case secondary
        /// The action on the red alert screen.
        case alert
        /// Unpairs and deletes everything.
        case destructive

        var fill: Color {
            switch self {
            case .primary: Palette.cream
            case .secondary, .destructive: Palette.card
            case .alert: Palette.ink
            }
        }

        var text: Color {
            switch self {
            case .primary: Palette.dial
            case .secondary, .alert: Palette.cream
            case .destructive: Palette.danger
            }
        }
    }

    public var kind: Kind
    /// Visible height. The area that reacts to a tap never gets smaller than the minimum of the platform.
    public var height: CGFloat?

    public init(_ kind: Kind, height: CGFloat? = nil) {
        self.kind = kind
        self.height = height
    }

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButtonBody(kind: kind, height: height, configuration: configuration)
    }

    /// How far the tap area has to reach beyond each edge of a button that is lower than allowed.
    nonisolated static func tapOutset(height: CGFloat, minimum: CGFloat) -> CGFloat {
        max(0, (minimum - height) / 2)
    }
}

extension ButtonStyle where Self == CapsuleButtonStyle {
    public static func couple(_ kind: CapsuleButtonStyle.Kind, height: CGFloat? = nil) -> CapsuleButtonStyle {
        CapsuleButtonStyle(kind, height: height)
    }
}

private struct CapsuleButtonBody: View {
    @Environment(\.screenMetrics) private var metrics
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let kind: CapsuleButtonStyle.Kind
    let height: CGFloat?
    let configuration: ButtonStyleConfiguration

    var body: some View {
        let visibleHeight = height ?? (metrics.family == .watch ? 40 : 50)
        let outset = CapsuleButtonStyle.tapOutset(height: visibleHeight, minimum: metrics.minimumTapHeight)
        configuration.label
            .typeStyle(.body)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(kind.text)
            .padding(.horizontal, visibleHeight * 0.4)
            .frame(maxWidth: .infinity, minHeight: visibleHeight)
            .background(kind.fill, in: Capsule())
            .opacity(opacity)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Rectangle().inset(by: -outset))
    }

    private var opacity: Double {
        if !isEnabled { return 0.4 }
        return configuration.isPressed ? 0.75 : 1
    }
}
