import SwiftUI

/// A list that can also be photographed at its end. `defaultScrollAnchor`, which `DemoScreenHost` uses for that, has
/// no effect on lists in watchOS.
struct ProbeList<Content: View>: View {
    @Environment(\.showsScreenEnd) private var showsScreenEnd
    @Namespace private var end
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { reader in
            List {
                content
                if showsScreenEnd {
                    Color.clear
                        .listRowBackground(Color.clear)
                        .id(end)
                }
            }
            .task {
                guard showsScreenEnd else { return }
                // The list has to know its rows before it can scroll to one of them.
                try? await Task.sleep(for: .milliseconds(300))
                reader.scrollTo(end, anchor: .bottom)
            }
        }
    }
}
