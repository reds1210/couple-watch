import CoupleKit
import SwiftUI

extension String {
    static let sampleProbeLog = """
        2026-01-01T08:00:00.412Z CoupleWatch workout start activity=mindAndBody
        2026-01-01T08:00:06.120Z CoupleWatch workout sample=1 gap=5.7 age=1.1 app=active
        2026-01-01T08:00:11.203Z CoupleWatch workout sample=2 gap=5.1 age=0.9 app=active
        2026-01-01T08:00:16.318Z CoupleWatch workout sample=3 gap=5.1 age=1.0 app=background
        2026-01-01T08:00:20.001Z CoupleWatchNotify push arrived at=service-extension id=- delay=0.812
        """
}

/// Shows a probe log. On the iPhone it can be shared, on the watch it can be sent to the iPhone.
struct ProbeLogView: View {
    /// The end of a day-long log is enough to see that something is being written.
    private static let visibleLines = 200

    let link: ProbeLink
    /// Fixed text for demo mode.
    var sample: String?

    @State private var text = ""
    #if os(iOS)
    @State private var showsWatchLog = false
    @State private var asksToClear = false
    #endif

    var body: some View {
        List {
            #if os(iOS)
            Picker(selection: $showsWatchLog) {
                Text(verbatim: "iPhone").tag(false)
                Text(verbatim: "Apple Watch").tag(true)
            } label: {
                Text(.Probe.device)
            }
            .pickerStyle(.segmented)
            #else
            sendButton
            #endif
            if text.isEmpty {
                Text(.Probe.logEmpty).foregroundStyle(.secondary)
            } else {
                Text(verbatim: text)
                    .font(.system(size: Self.fontSize, design: .monospaced))
                    #if os(iOS)
                    .textSelection(.enabled)
                    #endif
            }
        }
        .navigationTitle(Text(.Probe.logTitle))
        .task(id: reloadTrigger) { reload() }
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(role: .destructive) {
                    asksToClear = true
                } label: {
                    Label(.Probe.clearLog, systemImage: "trash")
                }
                .disabled(text.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: fileURL)
                    .disabled(text.isEmpty)
            }
        }
        .confirmationDialog(Text(.Probe.clearLogQuestion), isPresented: $asksToClear, titleVisibility: .visible) {
            Button(role: .destructive) {
                try? FileManager.default.removeItem(at: fileURL)
                reload()
            } label: {
                Text(.Probe.clearLog)
            }
        }
        #endif
    }

    #if os(iOS)
    private static let fontSize: CGFloat = 11

    private var fileURL: URL { showsWatchLog ? ProbeLink.watchLogURL : ProbeLog.shared.fileURL }

    private var reloadTrigger: [String] {
        ["\(showsWatchLog)", link.watchLogDate?.description ?? ""]
    }
    #else
    private static let fontSize: CGFloat = 9

    private var fileURL: URL { ProbeLog.shared.fileURL }

    private var reloadTrigger: String { "" }

    @ViewBuilder private var sendButton: some View {
        Button {
            link.sendLog()
        } label: {
            Label(.Probe.sendLog, systemImage: "iphone.and.arrow.forward.outward")
        }
        .disabled(text.isEmpty || link.logTransfer == .sending)
        switch link.logTransfer {
        case .idle: EmptyView()
        case .sending: Text(.Probe.sendingLog).foregroundStyle(.secondary)
        case .sent: Text(.Probe.logSent).foregroundStyle(.green)
        case .failed(let error): Text(verbatim: error).foregroundStyle(.red)
        }
    }
    #endif

    private func reload() {
        if let sample {
            text = sample
            return
        }
        let all = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
        text = all.split(separator: "\n").suffix(Self.visibleLines).joined(separator: "\n")
    }
}
