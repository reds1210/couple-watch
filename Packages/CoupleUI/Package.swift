// swift-tools-version: 6.2
import PackageDescription

// The visual layer: colours, type, buttons and dials. Views take plain value models and closures. Nothing in here knows
// about networking, HealthKit or haptics; the app maps its state to these models.
let package = Package(
    name: "CoupleUI",
    defaultLocalization: "zh-Hant",
    // macOS is only here so that CI can test the package and render pictures without a simulator.
    platforms: [.iOS("27.0"), .watchOS("27.0"), .macOS("15.0")],
    products: [
        .library(name: "CoupleUI", targets: ["CoupleUI"])
    ],
    targets: [
        .target(name: "CoupleUI", resources: [.process("Resources")]),
        // Renders views to PNG and puts them next to the pictures in docs/design. macOS only, never shipped.
        .executableTarget(name: "CoupleUISnapshots", dependencies: ["CoupleUI"]),
        .testTarget(name: "CoupleUITests", dependencies: ["CoupleUI"]),
    ]
)
