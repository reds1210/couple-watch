import Foundation
import Testing

@testable import CoupleCore

/// docs/test-vectors/v1.json, which the server and the test tools use as well.
struct Vectors: Decodable, Sendable {
    struct Box: Decodable, Sendable, CustomTestStringConvertible {
        let name: String
        let purpose: String
        let sender: Member
        let aad: String
        let plaintext: String
        let box: String

        var testDescription: String { name }

        /// The last part of the authenticated data names what the box belongs to.
        var context: BoxContext {
            let parts = aad.split(separator: "|").map(String.init)
            switch purpose {
            case "event": return .event(id: parts[5])
            case "state": return .state(Slot(rawValue: parts[5])!)
            case "live": return .live(session: parts[5], n: Int64(parts[6])!)
            default: return .blob(id: parts[5])
            }
        }
    }

    struct Pairing: Decodable, Sendable {
        let inviteId: String
        let inviteSecret: String
        let recipientPrivateKey: String
        let recipientPublicKey: String
        let info: String
        let aad: String
        let sealed: String
        let plaintext: String
    }

    struct Auth: Decodable, Sendable {
        let deviceId: String
        let token: String
        let secret: String
        let secretHash: String
    }

    let coupleId: String
    let epoch: Int
    let keyK: String
    let nonce: String
    let subkeys: [String: String]
    let boxes: [Box]
    let sasCode: String
    let pairing: Pairing
    let auth: Auth

    static let shared: Vectors = {
        // Tests/CoupleCoreTests/Support/Vectors.swift is five levels below the folder that contains Packages.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("docs/test-vectors/v1.json")
        do {
            return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: file))
        } catch {
            fatalError("Cannot read \(file.path): \(error)")
        }
    }()

    var keys: CoupleKeys {
        try! CoupleKeys(rawKey: Hex.decode(keyK)!, coupleId: coupleId, epoch: epoch)
    }
}
