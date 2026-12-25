#if os(macOS)
import AppKit
import SwiftUI

/// Renders pictures of the package without a simulator.
///
///     CoupleUISnapshots <output folder> [<folder with the pictures of the design>]
///
/// Writes one PNG per snapshot, a comparison with the design picture where there is one, and summary.md with numbers.
@main
struct SnapshotTool {
    @MainActor
    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 2 else {
            throw SnapshotError.usage
        }
        let output = URL(filePath: arguments[1], directoryHint: .isDirectory)
        let references = arguments.count > 2 ? URL(filePath: arguments[2], directoryHint: .isDirectory) : nil
        let comparisons = output.appending(path: "compare", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: comparisons, withIntermediateDirectories: true)

        var summary = "| Snapshot | Mean difference | Pixels that differ clearly |\n|---|---|---|\n"
        for snapshot in Snapshot.all {
            let picture = try Bitmap(snapshot.render())
            try picture.write(to: output.appending(path: "\(snapshot.name).png"))
            guard let references, let reference = snapshot.reference else { continue }

            let original = try Bitmap(contentsOf: references.appending(path: reference))
            guard original.width == picture.width, original.height == picture.height else {
                throw SnapshotError.sizeMismatch(snapshot.name)
            }
            let difference = picture.difference(to: original)
            let sheet = ComparisonSheet(
                name: snapshot.name, original: original, picture: picture, difference: difference.picture
            )
            try Bitmap(sheet.render()).write(to: comparisons.appending(path: "\(snapshot.name).png"))
            let mean = difference.mean.formatted(.percent.precision(.fractionLength(2)))
            let changed = difference.changed.formatted(.percent.precision(.fractionLength(2)))
            summary += "| \(snapshot.name) | \(mean) | \(changed) |\n"
        }
        try summary.write(to: output.appending(path: "summary.md"), atomically: true, encoding: .utf8)
        print(summary)
    }
}

enum SnapshotError: Error {
    case usage
    case notRendered(String)
    case unreadable(URL)
    case notWritten(URL)
    case sizeMismatch(String)
}

/// The picture of the design, the rendered one and three times their difference, side by side.
private struct ComparisonSheet: View {
    let name: String
    let original: Bitmap
    let picture: Bitmap
    let difference: Bitmap

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            panel("design", original)
            panel("rendered", picture)
            panel("difference x3", difference)
        }
        .padding(12)
        .background(.white)
    }

    private func panel(_ title: String, _ bitmap: Bitmap) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(name): \(title)")
                .font(.system(size: 13))
                .foregroundStyle(.black)
            Image(decorative: bitmap.image, scale: 1)
        }
    }

    @MainActor
    func render() throws -> CGImage {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 1
        guard let image = renderer.cgImage else { throw SnapshotError.notRendered(name) }
        return image
    }
}
#else
@main
enum SnapshotTool {
    static func main() {}
}
#endif
