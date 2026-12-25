import Foundation
import Testing
@testable import CoupleKit

struct PushTokenStoreTests {
    @Test func tokensAreLowerCaseHex() {
        #expect(PushTokenStore.hexString(Data([0x00, 0x0A, 0xFF, 0x10])) == "000aff10")
    }
}
