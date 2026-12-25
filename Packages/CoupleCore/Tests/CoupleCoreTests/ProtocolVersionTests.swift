import Testing
@testable import CoupleCore

@Test func protocolVersionIsOne() {
    #expect(ProtocolVersion.current == 1)
}
