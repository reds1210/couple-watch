import Foundation

/// Command line options of both apps, used by the screenshot script:
/// `simctl launch <device> <bundle> -demo -screen home`
public struct LaunchOptions: Equatable, Sendable {
    /// Sample data only: no server, no pairing, no permission prompts.
    public var isDemo: Bool

    /// Name of the screen to open directly.
    public var screen: String?

    public init(isDemo: Bool = false, screen: String? = nil) {
        self.isDemo = isDemo
        self.screen = screen
    }

    public init(arguments: [String]) {
        isDemo = arguments.contains("-demo")
        if let flag = arguments.firstIndex(of: "-screen"), arguments.indices.contains(flag + 1) {
            screen = arguments[flag + 1]
        } else {
            screen = nil
        }
    }

    public static let current = LaunchOptions(arguments: ProcessInfo.processInfo.arguments)

    /// Tells the screenshot script that a screen has been drawn. Written unbuffered, because the script reads the
    /// output file while the app is still running.
    public static func reportScreenReady(_ name: String) {
        FileHandle.standardOutput.write(Data("couple-screen-ready \(name)\n".utf8))
    }
}
