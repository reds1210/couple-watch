import CoupleKit
import SwiftUI

/// Marks a screen that the screenshot script can open with `-screen <name>`.
struct DemoScreenHost<Content: View>: View {
    let name: String
    @ViewBuilder let content: Content

    var body: some View {
        content.task {
            // Give layout and symbols a moment before the script takes its picture.
            try? await Task.sleep(for: .seconds(1))
            LaunchOptions.reportScreenReady(name)
        }
    }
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
