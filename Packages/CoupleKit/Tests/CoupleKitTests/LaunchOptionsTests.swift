import Testing
@testable import CoupleKit

struct LaunchOptionsTests {
    @Test func readsDemoAndScreen() {
        let options = LaunchOptions(arguments: ["Couple", "-demo", "-screen", "probe"])
        #expect(options == LaunchOptions(isDemo: true, screen: "probe"))
    }

    @Test func defaultsToARealLaunch() {
        #expect(LaunchOptions(arguments: ["Couple"]) == LaunchOptions(isDemo: false, screen: nil))
    }

    @Test func ignoresAScreenFlagWithoutValue() {
        #expect(LaunchOptions(arguments: ["Couple", "-screen"]).screen == nil)
    }
}
