import SwiftUI

/// Separator between the rows of a list.
public struct Hairline: View {
    public init() {}

    public var body: some View {
        Palette.line
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}
