// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CoupleCore",
    platforms: [.iOS("27.0"), .watchOS("27.0"), .macOS("15.0")],
    products: [
        .library(name: "CoupleCore", targets: ["CoupleCore"])
    ],
    dependencies: [
        // Only linked on Linux, where CryptoKit does not exist.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")
    ],
    targets: [
        .target(
            name: "CoupleCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))
            ]
        ),
        .testTarget(name: "CoupleCoreTests", dependencies: ["CoupleCore"]),
    ]
)
