import CoupleKit
import SwiftUI

/// Opens the screen that the screenshot script asks for with `-screen <name>`. With `<name>-end` it is scrolled to
/// its end.
struct DemoScreenHost<Content: View>: View {
    private static var endSuffix: String { "-end" }

    let request: String
    @ViewBuilder let content: (_ name: String) -> Content

    var body: some View {
        let showsEnd = request.hasSuffix(Self.endSuffix)
        content(showsEnd ? String(request.dropLast(Self.endSuffix.count)) : request)
            .defaultScrollAnchor(showsEnd ? .bottom : nil)
            .environment(\.showsScreenEnd, showsEnd)
            .task {
                // Give layout and symbols a moment before the script takes its picture.
                try? await Task.sleep(for: .seconds(1))
                LaunchOptions.reportScreenReady(request)
            }
    }
}

extension EnvironmentValues {
    /// Whether the picture should show the end of the screen, for views that ignore `defaultScrollAnchor`.
    @Entry var showsScreenEnd = false
}

/// Shown for a screen name that does not exist, so that a typo in the script is obvious in the picture.
struct UnknownScreenView: View {
    let name: String

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(.unknownScreen)
            } icon: {
                Image(systemName: "questionmark.square.dashed")
            }
        } description: {
            Text(verbatim: name)
        }
        .foregroundStyle(.red)
    }
}
