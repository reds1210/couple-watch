// swift-tools-version: 6.2
import PackageDescription

// Everything that needs an Apple framework but no user interface: HealthKit, location,
// WatchConnectivity, networking and Keychain. Pure logic belongs in CoupleCore.
let package = Package(
    name: "CoupleKit",
    // macOS is only here so that `swift test` can run in CI without a simulator.
    platforms: [.iOS("27.0"), .watchOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "CoupleKit", targets: ["CoupleKit"])
    ],
    dependencies: [
        .package(path: "../CoupleCore")
    ],
    targets: [
        .target(name: "CoupleKit", dependencies: ["CoupleCore"]),
        .testTarget(name: "CoupleKitTests", dependencies: ["CoupleKit"]),
    ]
)
