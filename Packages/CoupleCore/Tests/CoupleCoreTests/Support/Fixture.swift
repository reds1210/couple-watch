import Foundation

@testable import CoupleCore

/// Invented identifiers and keys. None of them exists outside of these tests.
enum Fixture {
    static let coupleId = Base64URL.encode((0..<16).map { UInt8($0 + 200) })
    static let inviteId = "\(coupleId).\(Base64URL.encode((0..<16).map { UInt8($0 + 80) }))"

    static func keys(epoch: Int = 1) -> CoupleKeys {
        try! CoupleKeys(rawKey: Data((0..<32).map { UInt8($0 + epoch) }), coupleId: coupleId, epoch: epoch)
    }

    static func token(_ member: Member, _ kind: DeviceKind = .phone) -> DeviceToken {
        let start: UInt8 = (member == .a ? 10 : 50) + (kind == .phone ? 0 : 20)
        let deviceId = Base64URL.encode((0..<16).map { start + $0 })
        let secret = Base64URL.encode((0..<32).map { start + $0 })
        return DeviceToken("\(coupleId).\(deviceId).\(secret)")!
    }
}
