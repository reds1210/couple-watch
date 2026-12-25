import SwiftUI

/// A measured value with its name.
struct ProbeRow: View {
    let title: LocalizedStringResource
    let value: Text

    init(_ title: LocalizedStringResource, _ value: Text) {
        self.title = title
        self.value = value
    }

    init(_ title: LocalizedStringResource, _ value: String) {
        self.init(title, Text(verbatim: value))
    }

    init(_ title: LocalizedStringResource, seconds: TimeInterval) {
        let text = seconds.formatted(.number.precision(.fractionLength(1)))
        self.init(title, Text(.Probe.seconds(value: text)))
    }

    var body: some View {
        LabeledContent {
            value.monospacedDigit()
        } label: {
            Text(title)
        }
    }
}
