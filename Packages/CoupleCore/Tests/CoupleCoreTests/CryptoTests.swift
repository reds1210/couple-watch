import Foundation
import Testing

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

@testable import CoupleCore

@Suite struct VectorTests {
    let vectors = Vectors.shared

    @Test func subkeys() throws {
        #expect(vectors.subkeys.count == 8)
        for (name, expected) in vectors.subkeys {
            let parts = name.split(separator: "/").map(String.init)
            let sender = try #require(Member(rawValue: parts[1]))
            let key = vectors.keys.subkey(parts[0], sender)
            #expect(key.withUnsafeBytes { Hex.encode($0) } == expected, "\(name)")
        }
    }

    @Test(arguments: Vectors.shared.boxes)
    func opensBox(_ box: Vectors.Box) throws {
        let keys = vectors.keys
        #expect(String(decoding: keys.authenticatedData(box.context, box.sender), as: UTF8.self) == box.aad)
        let sealed = try #require(Base64URL.decode(box.box))
        let content = try keys.open(sealed, as: box.context, from: box.sender)
        #expect(String(decoding: content, as: UTF8.self) == box.plaintext)
    }

    @Test(arguments: Vectors.shared.boxes)
    func sealsBox(_ box: Vectors.Box) throws {
        let nonce = try AES.GCM.Nonce(data: #require(Hex.decode(vectors.nonce)))
        let sealed = try vectors.keys.seal(Data(box.plaintext.utf8), as: box.context, from: box.sender, nonce: nonce)
        #expect(Base64URL.encode(sealed) == box.box)
    }

    @Test func pairingCode() {
        #expect(vectors.keys.pairingCode == vectors.sasCode)
    }

    @Test func opensSealedKey() throws {
        let pairing = vectors.pairing
        let invite = try PairingInvite(
            privateKey: #require(Hex.decode(pairing.recipientPrivateKey)),
            secret: #require(Hex.decode(pairing.inviteSecret)))
        #expect(Base64URL.encode(invite.publicKey) == pairing.recipientPublicKey)
        let key = try invite.open(pairing.sealed, inviteId: pairing.inviteId)
        #expect(Hex.encode(key) == pairing.plaintext)
        #expect(WireID.coupleId(ofInvite: pairing.inviteId) == pairing.aad)
    }

    @Test func deviceToken() throws {
        let token = try #require(DeviceToken(vectors.auth.token))
        #expect(token.coupleId == vectors.coupleId)
        #expect(token.deviceId == vectors.auth.deviceId)
        #expect(token.text == vectors.auth.token)
        #expect(token.authorizationHeader == "Bearer \(vectors.auth.token)")
        #expect(token.secretHash == vectors.auth.secretHash)
        #expect(RecoverySecret(vectors.auth.secret)?.hash == vectors.auth.secretHash)
    }

    @Test func contentOfTheEventBoxes() throws {
        let keys = vectors.keys
        func event(_ index: Int) throws -> CoupleEvent {
            let box = vectors.boxes[index]
            return try CoupleEvent(plaintext: keys.open(#require(Base64URL.decode(box.box)), as: box.context, from: box.sender))
        }
        #expect(try event(0).at == 1_798_214_576_742)
        #expect(try event(0).body == .touch(TouchBody(pattern: #require(TouchPattern(taps: [0, 180, 900])))))
        #expect(try event(1).body == .mood(MoodBody(mood: .calm, text: "想你了 ❤️")))
    }
}

@Suite struct CoupleKeysTests {
    let keys = Fixture.keys()
    let event = CoupleEvent(at: 1_000, body: .mood(MoodBody(mood: .happy)))

    func sealed(_ box: String, id: String = "id-1", sender: Member = .a, epoch: Int = 1) -> SealedEvent {
        SealedEvent(seq: 1, id: id, sender: sender, epoch: epoch, notify: .message, box: box, at: 2_000)
    }

    @Test func roundTrips() throws {
        let box = try keys.seal(event, id: "id-1", from: .a)
        #expect(try keys.open(sealed(box)) == event)

        let state = StateBody.mood(CurrentMood(mood: .tired, at: 5))
        let stateBox = try keys.seal(state, from: .b)
        let sealedState = SealedState(sender: .b, slot: .mood, rev: 1, epoch: 1, at: 5, box: stateBox)
        #expect(try keys.open(sealedState) == state)

        let live = try keys.seal(.cheer(at: 7), session: "s", n: 3, from: .b)
        let item = SealedLiveItem(cursor: 1, sender: .b, n: 3, epoch: 1, box: live, at: 8)
        #expect(try keys.open(item, session: "s") == .cheer(at: 7))

        let audio = Data((0..<2_000).map { UInt8(truncatingIfNeeded: $0) })
        let blob = try keys.sealBlob(audio, id: "blob-1", from: .a)
        #expect(blob.count == audio.count + 28)
        #expect(try keys.openBlob(blob, id: "blob-1", from: .a) == audio)
    }

    @Test func aNewNonceEveryTime() throws {
        let boxes = try (0..<20).map { _ in try keys.seal(event, id: "id-1", from: .a) }
        #expect(Set(boxes.map { $0.prefix(16) }).count == 20)
    }

    @Test func rejectsAChangedBox() throws {
        let box = try keys.seal(event, id: "id-1", from: .a)
        let bytes = try #require(Base64URL.decode(box))
        // One bit in the nonce, in the content and in the tag.
        for index in [0, 12, bytes.count - 1] {
            var changed = bytes
            changed[index] ^= 1
            #expect(throws: CoupleCryptoError.authenticationFailed) {
                try keys.open(sealed(Base64URL.encode(changed)))
            }
        }
        #expect(throws: CoupleCryptoError.authenticationFailed) {
            try keys.open(sealed(Base64URL.encode(bytes.dropLast())))
        }
        #expect(throws: CoupleCryptoError.malformedBox) { try keys.open(sealed("not base64url!")) }
        #expect(throws: CoupleCryptoError.malformedBox) { try keys.open(sealed("AAAA")) }
        #expect(throws: CoupleCryptoError.malformedBox) { try keys.open(sealed("")) }
    }

    @Test func rejectsABoxInTheWrongPlace() throws {
        let box = try keys.seal(event, id: "id-1", from: .a)
        #expect(throws: CoupleCryptoError.authenticationFailed) { try keys.open(sealed(box, sender: .b)) }
        #expect(throws: CoupleCryptoError.authenticationFailed) { try keys.open(sealed(box, id: "id-2")) }
        #expect(throws: CoupleCryptoError.otherEpoch(2)) { try keys.open(sealed(box, epoch: 2)) }
        // The epoch is authenticated as well: the same K under another number does not open it.
        let nextEpoch = try CoupleKeys(rawKey: keys.rawKey, coupleId: keys.coupleId, epoch: 2)
        #expect(throws: CoupleCryptoError.authenticationFailed) { try nextEpoch.open(sealed(box, epoch: 2)) }
        // Nor does another pair or another key.
        let otherPair = try CoupleKeys(rawKey: keys.rawKey, coupleId: WireID.session(), epoch: 1)
        #expect(throws: CoupleCryptoError.authenticationFailed) { try otherPair.open(sealed(box)) }
        let otherKey = try CoupleKeys(rawKey: CoupleKeys.newRawKey(), coupleId: keys.coupleId, epoch: 1)
        #expect(throws: CoupleCryptoError.authenticationFailed) { try otherKey.open(sealed(box)) }
    }

    @Test func rejectsAStateFromAnotherSlot() throws {
        let box = try keys.seal(.mood(CurrentMood(mood: .calm, at: 1)), from: .a)
        let moved = SealedState(sender: .a, slot: .profile, rev: 1, epoch: 1, at: 1, box: box)
        #expect(throws: CoupleCryptoError.authenticationFailed) { try keys.open(moved) }
    }

    @Test func rejectsALiveMessageWithAnotherNumberOrSession() throws {
        let box = try keys.seal(.bye, session: "one", n: 5, from: .a)
        func item(n: Int64) -> SealedLiveItem {
            SealedLiveItem(cursor: 1, sender: .a, n: n, epoch: 1, box: box, at: 0)
        }
        #expect(try keys.open(item(n: 5), session: "one") == .bye)
        #expect(throws: CoupleCryptoError.authenticationFailed) { try keys.open(item(n: 6), session: "one") }
        #expect(throws: CoupleCryptoError.authenticationFailed) { try keys.open(item(n: 5), session: "two") }
    }

    @Test func genuineButUnreadable() throws {
        let box = try keys.sealText(Data("[1,2]".utf8), as: .event(id: "id-1"), from: .a)
        #expect(throws: CoupleCryptoError.unreadableContent) { try keys.open(sealed(box)) }
    }

    @Test func eventsFromPushNotifications() throws {
        func push(_ box: String?, sender: Member = .b, epoch: Int = 1) -> PushEvent {
            PushEvent(seq: 1, id: "id-1", sender: sender, epoch: epoch, box: box)
        }
        let box = try keys.seal(event, id: "id-1", from: .b)
        #expect(try keys.open(push(box)) == event)
        // It was too large for a push. That is no error, there is just nothing to open.
        #expect(try keys.open(push(nil)) == nil)
        #expect(throws: CoupleCryptoError.authenticationFailed) { try keys.open(push(box, sender: .a)) }
        #expect(throws: CoupleCryptoError.otherEpoch(2)) { try keys.open(push(box, epoch: 2)) }
    }

    @Test func deletedStateHasNoContent() throws {
        let state = SealedState(sender: .a, slot: .health, rev: 1, epoch: 1, at: 1, box: nil)
        #expect(try keys.open(state) == nil)
    }

    @Test func sizeLimits() throws {
        let largest = Data(count: WireLimits.maximumBoxContent)
        // The limits count the bytes before base64url.
        for context in [BoxContext.event(id: "id"), .state(.health)] {
            let box = try keys.sealText(largest, as: context, from: .a)
            #expect(Base64URL.decode(box)?.count == 64 * 1024)
            #expect(throws: CoupleCryptoError.tooLarge) { try keys.sealText(largest + [0], as: context, from: .a) }
        }
        let live = BoxContext.live(session: "s", n: 1)
        let small = Data(count: 4 * 1024 - WireLimits.sealingOverhead)
        let message = try keys.sealText(small, as: live, from: .a)
        #expect(Base64URL.decode(message)?.count == 4 * 1024)
        #expect(throws: CoupleCryptoError.tooLarge) { try keys.sealText(small + [0], as: live, from: .a) }
        let blob = try keys.sealBlob(Data(count: WireLimits.maximumBlobContent), id: "id", from: .a)
        #expect(blob.count == 512 * 1024)
        #expect(throws: CoupleCryptoError.tooLarge) {
            try keys.sealBlob(Data(count: WireLimits.maximumBlobContent + 1), id: "id", from: .a)
        }
    }

    @Test func invalidKeys() {
        #expect(throws: CoupleCryptoError.invalidKey) {
            try CoupleKeys(rawKey: Data(count: 31), coupleId: "c", epoch: 1)
        }
        #expect(throws: CoupleCryptoError.invalidKey) {
            try CoupleKeys(rawKey: Data(count: 32), coupleId: "c", epoch: 0)
        }
        #expect(CoupleKeys.newRawKey().count == 32)
        #expect(CoupleKeys.newRawKey() != CoupleKeys.newRawKey())
    }

    @Test func secretsAreNotPrinted() throws {
        let secret = RecoverySecret()
        let invite = PairingInvite()
        let link = try invite.link(inviteId: Fixture.inviteId)
        let record = RecoveryRecord(member: .a, keys: keys, recoverySecret: secret)
        let handover = WatchHandover(member: .a, token: Fixture.token(.a), keys: keys)
        for value in [keys, Fixture.token(.a), secret, invite, link, record, handover] as [Any] {
            var text = "\(value) \(String(reflecting: value))"
            dump(value, to: &text)
            for hidden in [
                Hex.encode(keys.rawKey), Base64URL.encode(keys.rawKey), Fixture.token(.a).text, secret.text,
                Base64URL.encode(link.secret), Hex.encode(link.secret),
            ] {
                #expect(!text.contains(hidden))
            }
            #expect(!text.contains("32 bytes"), "The mirror still shows a key: \(text)")
        }
    }
}

@Suite struct PairingTests {
    @Test func bothPhonesGetTheSameKey() throws {
        let invite = PairingInvite()
        let text = try invite.link(inviteId: Fixture.inviteId).text

        // The other phone scans the code.
        let link = try InviteLink(text)
        let key = CoupleKeys.newRawKey()
        let sealed = try link.seal(key)

        // The inviting phone was restarted in between.
        let restored = try PairingInvite(savedState: invite.savedState)
        let opened = try restored.open(sealed, inviteId: Fixture.inviteId)
        #expect(opened == key)

        let first = try CoupleKeys(rawKey: key, coupleId: link.coupleId, epoch: 1)
        let second = try CoupleKeys(rawKey: opened, coupleId: Fixture.coupleId, epoch: 1)
        #expect(first.pairingCode == second.pairingCode)
        #expect(first.pairingCode.count == 6)
    }

    @Test func anAnswerFromSomeoneWithoutTheLinkIsRefused() throws {
        let invite = PairingInvite()
        // The server knows the invitation and the public key, but not the secret.
        let forged = try InviteLink(
            inviteId: Fixture.inviteId, publicKey: invite.publicKey, secret: SecureRandom.bytes(32))
        let sealed = try forged.seal(CoupleKeys.newRawKey())
        #expect(throws: CoupleCryptoError.authenticationFailed) {
            try invite.open(sealed, inviteId: Fixture.inviteId)
        }
    }

    @Test func anAnswerBelongsToOneInvitation() throws {
        let invite = PairingInvite()
        let sealed = try invite.link(inviteId: Fixture.inviteId).seal(CoupleKeys.newRawKey())
        let other = "\(Fixture.coupleId).\(WireID.session())"
        #expect(throws: CoupleCryptoError.authenticationFailed) { try invite.open(sealed, inviteId: other) }
        #expect(throws: CoupleCryptoError.malformedBox) { try invite.open(sealed, inviteId: "nonsense") }
        #expect(throws: CoupleCryptoError.malformedBox) {
            try invite.open(String(sealed.dropLast(4)), inviteId: Fixture.inviteId)
        }
    }

    @Test func linkFormat() throws {
        let vectors = Vectors.shared.pairing
        let secret = try #require(Hex.decode(vectors.inviteSecret))
        let link = try InviteLink(
            inviteId: vectors.inviteId, publicKey: #require(Base64URL.decode(vectors.recipientPublicKey)),
            secret: secret)
        #expect(
            link.text == "couple://invite#v=1&i=\(vectors.inviteId)&k=\(vectors.recipientPublicKey)"
                + "&s=\(Base64URL.encode(secret))")
        #expect(try InviteLink(link.text) == link)
        #expect(link.coupleId == Vectors.shared.coupleId)
    }

    @Test func partsInAnyOrderAndUnknownParts() throws {
        let link = try PairingInvite().link(inviteId: Fixture.inviteId)
        let key = Base64URL.encode(link.publicKey)
        let secret = Base64URL.encode(link.secret)
        let text = "couple://invite#s=\(secret)&k=\(key)&new=1&i=\(link.inviteId)&v=1"
        #expect(try InviteLink(text) == link)
    }

    @Test func theNameOfTheInvitingPerson() throws {
        let invite = PairingInvite()
        // An invented name that would break the link without the encoding.
        let link = try invite.link(inviteId: Fixture.inviteId, name: " \u{5C0F}\u{8C93} & k=1#é ")
        #expect(link.name == "\u{5C0F}\u{8C93} & k=1#é")
        #expect(link.text.hasSuffix("&n=%E5%B0%8F%E8%B2%93%20%26%20k%3D1%23%C3%A9"))
        let read = try InviteLink(link.text)
        #expect(read == link)
        // It is only for display. The key does not depend on it.
        let key = CoupleKeys.newRawKey()
        #expect(try invite.open(read.seal(key), inviteId: Fixture.inviteId) == key)

        for name in [nil, "", " \n"] {
            let link = try invite.link(inviteId: Fixture.inviteId, name: name)
            #expect(link.name == nil && !link.text.contains("&n="))
        }
        // The QR code must stay easy to scan, and no character is cut in half.
        let long = try invite.link(inviteId: Fixture.inviteId, name: String(repeating: "\u{8C93}", count: 21))
        #expect(long.name == String(repeating: "\u{8C93}", count: 20))
        // A damaged name does not make the invitation useless.
        #expect(try InviteLink(invite.link(inviteId: Fixture.inviteId).text + "&n=%E5%B0").name == nil)
    }

    /// Whoever is not nearby gets the link in a message, and may copy more than the link.
    @Test func findsTheLinkInAPastedText() throws {
        let link = try PairingInvite().link(inviteId: Fixture.inviteId, name: "Kiwi")
        for text in [" \(link.text)", "\(link.text)\n", "Look: \(link.text) See you", "\n\(link.text)\r\n\n"] {
            #expect(try InviteLink(text) == link, "\(text)")
        }
    }

    @Test func refusesOtherTexts() throws {
        let link = try PairingInvite().link(inviteId: Fixture.inviteId)
        let key = Base64URL.encode(link.publicKey)
        let secret = Base64URL.encode(link.secret)
        let good = link.text
        for text in [
            "", "https://example.com", "couple://invite", "couple://invite?v=1", "couple://other#v=1",
            "COUPLE://invite#v=1",
        ] {
            #expect(throws: InviteLinkError.notAnInvitation, "\(text)") { try InviteLink(text) }
        }
        #expect(throws: InviteLinkError.unsupportedVersion("2")) {
            try InviteLink(good.replacingOccurrences(of: "v=1", with: "v=2"))
        }
        for text in [
            "couple://invite#", "couple://invite#v=1", "couple://invite#v=1&i=\(link.inviteId)&k=\(key)",
            good + "&s=\(secret)",  // twice
            good + "&",
            String(good.dropLast()),  // cut off
            good + "=",
            good + "&n=a&n=b",
            good.replacingOccurrences(of: key, with: Base64URL.encode(Data(count: 31))),
            good.replacingOccurrences(of: link.inviteId, with: Fixture.coupleId),
            good.replacingOccurrences(of: link.inviteId, with: link.inviteId + ".x"),
        ] {
            #expect(throws: InviteLinkError.damaged, "\(text)") { try InviteLink(text) }
        }
    }

    @Test func records() throws {
        let record = RecoveryRecord(member: .b, keys: Fixture.keys(epoch: 3), recoverySecret: RecoverySecret())
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(RecoveryRecord.self, from: data) == record)
        let names = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        #expect(Set(names) == ["coupleId", "member", "K", "epoch", "recoverySecret"])

        let handover = WatchHandover(member: .b, token: Fixture.token(.b), keys: Fixture.keys())
        let handoverData = try JSONEncoder().encode(handover)
        #expect(try JSONDecoder().decode(WatchHandover.self, from: handoverData) == handover)
    }

    @Test func malformedTokens() {
        let good = Fixture.token(.a).text
        #expect(DeviceToken(good) != nil)
        for text in ["", "a.b.c", good + ".", good + "A", String(good.dropLast()), good.replacingOccurrences(of: ".", with: "-")] {
            #expect(DeviceToken(text) == nil, "\(text)")
        }
        #expect(RecoverySecret("short") == nil)
        #expect(RecoverySecret(RecoverySecret().text) != nil)
    }
}
