#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An opaque sRGB picture with four bytes per pixel, so that pictures from different sources can be compared.
struct Bitmap {
    let width: Int
    let height: Int
    let image: CGImage
    private let bytes: [UInt8]

    init(_ source: CGImage) throws {
        let width = source.width
        let height = source.height
        self = try Self.draw(width: width, height: height) { context in
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    init(contentsOf url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw SnapshotError.unreadable(url) }
        try self.init(image)
    }

    private init(width: Int, height: Int, image: CGImage, bytes: [UInt8]) {
        self.width = width
        self.height = height
        self.image = image
        self.bytes = bytes
    }

    func write(to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw SnapshotError.notWritten(url) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw SnapshotError.notWritten(url) }
    }

    struct Difference {
        let picture: Bitmap
        /// Mean difference of all channels, from 0 to 1.
        let mean: Double
        /// Share of pixels with a channel that is off by more than a quarter of the range.
        let changed: Double
    }

    func difference(to other: Bitmap) -> Difference {
        var result = [UInt8](repeating: 255, count: bytes.count)
        var total = 0
        var changed = 0
        for pixel in stride(from: 0, to: bytes.count, by: 4) {
            var largest = 0
            for channel in pixel..<(pixel + 3) {
                let distance = abs(Int(bytes[channel]) - Int(other.bytes[channel]))
                total += distance
                largest = max(largest, distance)
                result[channel] = UInt8(min(255, distance * 3))
            }
            if largest > 64 { changed += 1 }
        }
        let pixels = width * height
        let picture = (try? Self.draw(width: width, height: height) { context in
            context.data?.copyMemory(from: result, byteCount: result.count)
        }) ?? self
        return Difference(
            picture: picture,
            mean: Double(total) / Double(pixels * 3 * 255),
            changed: Double(changed) / Double(pixels)
        )
    }

    private static func draw(width: Int, height: Int, _ content: (CGContext) -> Void) throws -> Bitmap {
        let bytesPerRow = width * 4
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        else { throw SnapshotError.notRendered("bitmap") }
        content(context)
        guard let image = context.makeImage(), let data = context.data else {
            throw SnapshotError.notRendered("bitmap")
        }
        let bytes = [UInt8](UnsafeRawBufferPointer(start: data, count: bytesPerRow * height))
        return Bitmap(width: width, height: height, image: image, bytes: bytes)
    }
}
#endif
