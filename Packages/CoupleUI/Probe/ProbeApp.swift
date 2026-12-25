import CoupleUI
import SwiftUI
import UIKit
import WatchKit

// Temporary. Shows the proof screens on a watch simulator and reports what the system makes of the fonts.

@main
struct ProbeApp: App {
    var body: some Scene {
        WindowGroup { ProbeRoot() }
    }
}

func report(_ line: String) {
    FileHandle.standardError.write(Data(("probe: " + line + "\n").utf8))
}

struct ProbeRoot: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    private var screen: String { UserDefaults.standard.string(forKey: "screen") ?? "partner" }

    var body: some View {
        Group {
            switch screen {
            case "numbers": NumbersProof()
            case "type": TypeProbe()
            case "small": SmallDialProof()
            case "buttons": ScrollViewReader { reader in
                ScrollView { Specimen().id("specimen") }.onAppear { reader.scrollTo("specimen", anchor: .bottom) }
            }
            case "styles": ScrollView { Specimen() }
            case "numbers-xxxl": NumbersProof().dynamicTypeSize(.xxxLarge)
            case "numbers-ax2": NumbersProof().dynamicTypeSize(.accessibility2)
            case "partner-ax2": PartnerProof().dynamicTypeSize(.accessibility2)
            default: PartnerProof()
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.onAppear {
                    report("size \(proxy.size) safe area \(proxy.safeAreaInsets)")
                }
            }
        }
        .onAppear {
            let device = WKInterfaceDevice.current()
            report("screen \(device.screenBounds) category \(device.preferredContentSizeCategory) type size \(typeSize)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { report("ready \(screen)") }
        }
    }
}

/// Twenty digits of B612 are 20 x 0.65 em wide, so the width tells the size that is really used.
struct TypeProbe: View {
    private let styles: [(String, Font.TextStyle, UIFont.TextStyle)] = [
        ("largeTitle", .largeTitle, .largeTitle), ("title3", .title3, .title3), ("body", .body, .body),
        ("caption", .caption, .caption1), ("caption2", .caption2, .caption2), ("footnote", .footnote, .footnote),
    ]
    private let sizes: [CGFloat] = [11, 15, 20, 43, 62]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Text(verbatim: "Type").onAppear {
                    for (name, _, style) in styles {
                        let system = UIFont.preferredFont(forTextStyle: style)
                        let values = sizes.map { "\($0)->\(UIFontMetrics(forTextStyle: style).scaledValue(for: $0))" }
                        report("metrics \(name) system \(system.pointSize) line \(system.lineHeight) \(values)")
                    }
                }
                ForEach(styles, id: \.0) { name, style, _ in
                    ForEach(sizes, id: \.self) { size in
                        Text(verbatim: "00000000000000000000")
                            .font(.b612(.bold, size: size, relativeTo: style))
                            .fixedSize()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                                report("swiftui \(name) \(size)->\(width / 13)")
                            }
                    }
                }
                Text(verbatim: "00000000000000000000")
                    .font(.b612(.bold, fixedSize: 20))
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                        report("swiftui fixed 20.0->\(width / 13)")
                    }
            }
        }
    }
}
