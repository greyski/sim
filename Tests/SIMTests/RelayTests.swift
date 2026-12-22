import CryptoKit
import Foundation
import Testing
@testable import SIM
@testable import SIMCore

extension Sandboxed {
    @Suite struct RelayCryptoTests {
        private let keys = RelayKeys(secret: Pairing.fresh(service: "test").key)

        @Test func sealedFramesRoundTrip() throws {
            let payload = Data(#"{"hello":{"device":"phone"}}"#.utf8)
            let up = try keys.seal(payload, from: .phone)
            #expect(up != payload)
            #expect(try keys.open(up, as: .mac) == payload)
            let down = try keys.seal(payload, from: .mac)
            #expect(try keys.open(down, as: .phone) == payload)
        }

        /// A push note opens only on a phone with the same pairing, and isn't a relay frame.
        @Test func pushNotesOpenOnlyWithTheirPairing() throws {
            let note = PushNote(chat: "abc", name: "ScriptGoblin")
            let sealed = try keys.sealPush(note)
            #expect(!sealed.contains("ScriptGoblin"))
            #expect(sealed.count <= 1024)   // the relay's limit
            #expect(keys.openPush(sealed) == note)
            #expect(RelayKeys(secret: Pairing.fresh(service: "other").key).openPush(sealed) == nil)
            let frame = try keys.seal(JSONEncoder().encode(note), from: .mac).base64EncodedString()
            #expect(keys.openPush(frame) == nil)
        }

        /// A done alert's picture is the buddy's icon on its color, and a note from an
        /// older Mac, with no icon, still opens and simply has no picture.
        @Test func donePictureRendersFromTheNote() throws {
            let png = try #require(DoneNotification.picture(PushNote(chat: "c", name: "Bud", icon: IconCatalog.robot, tint: "plum")))
            let image = try #require(BuddyAvatar.icon(at: {
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("avatar-\(UUID()).png")
                try? png.write(to: u)
                return u
            }()))
            #expect(image.width == 256 && image.height == 256)
            let old = try keys.seal(Data(#"{"chat":"c","name":"Bud"}"#.utf8), from: .mac, context: Data("push".utf8))
            let note = try #require(keys.openPush(old.base64EncodedString()))
            #expect(note.icon == nil && DoneNotification.picture(note) == nil)
        }

        @Test func directionKeysDiffer() {
            let a = keys.sealingKey(from: .mac).withUnsafeBytes { Data($0) }
            let b = keys.sealingKey(from: .phone).withUnsafeBytes { Data($0) }
            #expect(a != b)
        }

        @Test func reflectedFrameFailsToOpen() throws {
            let frame = try keys.seal(Data("send".utf8), from: .phone)
            #expect(throws: (any Error).self) { try keys.open(frame, as: .phone) }
            let back = try keys.seal(Data("update".utf8), from: .mac)
            #expect(throws: (any Error).self) { try keys.open(back, as: .mac) }
        }

        @Test func tamperedOrForeignFramesFail() throws {
            var frame = try keys.seal(Data("hi".utf8), from: .mac)
            frame[frame.count - 1] ^= 1
            #expect(throws: (any Error).self) { try keys.open(frame, as: .phone) }
            let other = RelayKeys(secret: Pairing.fresh(service: "test").key)
            let foreign = try other.seal(Data("hi".utf8), from: .mac)
            #expect(throws: (any Error).self) { try keys.open(foreign, as: .phone) }
        }

        @Test func contextMustMatch() throws {
            let frame = try keys.seal(Data("hi".utf8), from: .mac, context: Data([1, 2]))
            #expect(try keys.open(frame, as: .phone, context: Data([1, 2])) == Data("hi".utf8))
            #expect(throws: (any Error).self) { try keys.open(frame, as: .phone, context: Data([1, 3])) }
        }

        @Test func roomIsStablePerKey() {
            let secret = Pairing.fresh(service: "test").key
            let room = RelayKeys(secret: secret).room
            #expect(room == RelayKeys(secret: secret).room)
            #expect(room != RelayKeys(secret: Pairing.fresh(service: "test").key).room)
            #expect(room.count == 64 && room.allSatisfy(\.isHexDigit))
            // The room isn't simply a hash of the key.
            let plain = SHA256.hash(data: secret).map { String(format: "%02x", $0) }.joined()
            #expect(room != plain)
        }
    }

    @Suite struct RelaySessionTests {
        private let keys = RelayKeys(secret: Pairing.fresh(service: "test").key)

        /// Runs the hello exchange the way both sides do when the relay says the other is up.
        private func meet(_ a: inout RelaySession, _ b: inout RelaySession) throws {
            let helloA = try a.restart(), helloB = try b.restart()
            guard case .peer(_, let fromB?) = try b.open(helloA), case .peer(_, let fromA?) = try a.open(helloB) else {
                Issue.record("no answer"); return
            }
            _ = try a.open(fromB)
            _ = try b.open(fromA)
        }

        private func message(_ s: inout RelaySession, _ frame: Data) throws -> Data? {
            guard case .message(let d) = try s.open(frame) else { return nil }
            return d
        }

        @Test func messagesFlowAfterHellos() throws {
            var mac = RelaySession(keys: keys, role: .mac), phone = RelaySession(keys: keys, role: .phone)
            #expect(throws: (any Error).self) { try phone.seal(Data("early".utf8)) }
            try meet(&mac, &phone)
            #expect(mac.isReady && phone.isReady)
            let up = try phone.seal(Data("send".utf8))
            #expect(try message(&mac, up) == Data("send".utf8))
            let down = try mac.seal(Data("update".utf8))
            #expect(try message(&phone, down) == Data("update".utf8))
        }

        @Test func oneSidedHelloStillPairs() throws {
            var mac = RelaySession(keys: keys, role: .mac), phone = RelaySession(keys: keys, role: .phone)
            guard case .peer(true, let answer?) = try mac.open(try phone.restart()) else {
                Issue.record("no answer"); return
            }
            guard case .peer(true, nil) = try phone.open(answer) else { Issue.record("answered an answer"); return }
            #expect(try message(&mac, try phone.seal(Data("hi".utf8))) == Data("hi".utf8))
            #expect(try message(&phone, try mac.seal(Data("yo".utf8))) == Data("yo".utf8))
        }

        @Test func replayedAndReorderedFramesFail() throws {
            var mac = RelaySession(keys: keys, role: .mac), phone = RelaySession(keys: keys, role: .phone)
            try meet(&mac, &phone)
            let first = try phone.seal(Data("1".utf8)), second = try phone.seal(Data("2".utf8))
            #expect(try message(&mac, second) == Data("2".utf8))
            #expect(throws: (any Error).self) { try mac.open(second) }
            #expect(throws: (any Error).self) { try mac.open(first) }
        }

        @Test func framesFromAnEarlierSessionFailAfterRestart() throws {
            var mac = RelaySession(keys: keys, role: .mac), phone = RelaySession(keys: keys, role: .phone)
            try meet(&mac, &phone)
            let old = try phone.seal(Data("send".utf8))
            #expect(try message(&mac, old) == Data("send".utf8))
            // The Mac restarts: a brand new session meets the same phone.
            var restarted = RelaySession(keys: keys, role: .mac)
            try meet(&restarted, &phone)
            #expect(throws: (any Error).self) { try restarted.open(old) }
            #expect(try message(&restarted, try phone.seal(Data("new".utf8))) == Data("new".utf8))
        }

        @Test func restartedSenderIsHeardAgain() throws {
            var mac = RelaySession(keys: keys, role: .mac), phone = RelaySession(keys: keys, role: .phone)
            try meet(&mac, &phone)
            for i in 0..<5 { _ = try message(&mac, try phone.seal(Data("\(i)".utf8))) }
            // The phone app restarts with its counter back at the start.
            var fresh = RelaySession(keys: keys, role: .phone)
            guard case .peer(true, let answer?) = try mac.open(try fresh.restart()) else {
                Issue.record("no answer"); return
            }
            _ = try fresh.open(answer)
            #expect(try message(&mac, try fresh.seal(Data("back".utf8))) == Data("back".utf8))
        }

        @Test func replayedHelloDoesNotReopenOldFrames() throws {
            var mac = RelaySession(keys: keys, role: .mac), phone = RelaySession(keys: keys, role: .phone)
            let oldHello = try phone.restart()
            guard case .peer(_, let answer?) = try mac.open(oldHello) else { Issue.record("no answer"); return }
            _ = try phone.open(answer)
            let old = try phone.seal(Data("send".utf8))
            _ = try message(&mac, old)
            // A relay replaying the hello forces a new nonce, never a second delivery.
            _ = try mac.open(oldHello)
            #expect(throws: (any Error).self) { try mac.open(old) }
        }

        @Test func reflectedAndForeignHellosFail() throws {
            var mac = RelaySession(keys: keys, role: .mac)
            let hello = try mac.restart()
            #expect(throws: (any Error).self) { try mac.open(hello) }
            var stranger = RelaySession(keys: RelayKeys(secret: Pairing.fresh(service: "x").key), role: .phone)
            #expect(throws: (any Error).self) { try mac.open(try stranger.restart()) }
        }
    }

    @Suite struct ReassemblerTests {
        @Test func piecesRoundTrip() {
            var r = Reassembler()
            let big = Data((0..<10_000).map { UInt8($0 % 251) })
            let pieces = Reassembler.pieces(of: big, chunk: 1000)
            #expect(pieces.count == 10)
            #expect(pieces.dropLast().allSatisfy { r.add($0) == nil })
            #expect(r.add(pieces.last!) == big)
            #expect(r.pending == 0 && r.buffered == 0)
        }

        @Test func capsOpenMessages() {
            var r = Reassembler(maxPartial: 4)
            let messages = (0..<6).map { Reassembler.pieces(of: Data(repeating: UInt8($0), count: 20), chunk: 10) }
            for m in messages { #expect(r.add(m[0]) == nil) }
            #expect(r.pending == 4)
            // The two oldest were dropped to make room; their tails come out
            // incomplete, which the session then fails to open.
            #expect(r.add(messages[0][1]) != Data(repeating: 0, count: 20))
            #expect(r.add(messages[5][1]) == Data(repeating: 5, count: 20))
        }

        @Test func capsBufferedBytes() {
            var r = Reassembler(maxPartial: 10, maxBuffered: 100, maxMessage: 1000)
            let a = Reassembler.pieces(of: Data(repeating: 1, count: 120), chunk: 60)
            let b = Reassembler.pieces(of: Data(repeating: 2, count: 120), chunk: 60)
            #expect(r.add(a[0]) == nil)
            #expect(r.add(b[0]) == nil)
            // `a` was dropped to make room for `b`.
            #expect(r.pending == 1 && r.buffered == 60)
            #expect(r.add(b[1]) == Data(repeating: 2, count: 120))
            #expect(r.buffered == 0)
        }

        @Test func dropsOversizedMessages() {
            var r = Reassembler(maxMessage: 100)
            let big = Reassembler.pieces(of: Data(repeating: 3, count: 180), chunk: 60)
            #expect(r.add(big[0]) == nil)
            #expect(r.add(big[1]) == nil)
            #expect(r.pending == 0 && r.buffered == 0)
        }

        @Test func shortPiecesAreIgnored() {
            var r = Reassembler()
            #expect(r.add(Data([0, 1, 2])) == nil)
            #expect(r.pending == 0)
        }
    }

    @Suite struct RelayPairingTests {
        @Test func linkWithoutRelayUsesDefault() throws {
            let p = Pairing.fresh(service: "Studio Mac")
            #expect(!p.url.absoluteString.contains("r="))
            let back = try #require(Pairing(url: p.url))
            #expect(back.relay == nil)
            #expect(back.relayURL == Pairing.defaultRelay)
        }

        @Test func linkWithRelayRoundTrips() throws {
            var p = Pairing.fresh(service: "Studio Mac")
            p.relay = URL(string: "wss://relay.example.com/sim")
            let back = try #require(Pairing(url: p.url))
            #expect(back == p)
            #expect(back.relayURL.absoluteString == "wss://relay.example.com/sim")
        }

        @Test func unusableRelayFallsBackToDefault() throws {
            let p = Pairing.fresh(service: "Mac")
            let link = p.url.absoluteString + "&r=" + "https://example.com".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            let back = try #require(Pairing(url: URL(string: link)!))
            #expect(back.relay == nil)
        }

        @Test func oldStoredPairingsDecode() throws {
            let json = #"{"service":"Mac","key":"\#(Data(repeating: 7, count: 32).base64EncodedString())"}"#
            let p = try JSONDecoder().decode(Pairing.self, from: Data(json.utf8))
            #expect(p.relay == nil && p.key.count == 32)
        }
    }

    /// Two channels talking through a running relay. Start one with
    /// `npx wrangler dev --local` in relay/, then run with
    /// `SIM_RELAY_TEST_URL=ws://127.0.0.1:8787 swift test --filter RelayLiveTests`.
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIM_RELAY_TEST_URL"] != nil))
    @MainActor struct RelayLiveTests {
        private let url = URL(string: ProcessInfo.processInfo.environment["SIM_RELAY_TEST_URL"] ?? "ws://127.0.0.1:8787")!

        @Test func peersExchangeSealedFrames() async throws {
            let keys = Pairing.fresh(service: "test").relayKeys
            let mac = RelayChannel(url: url, role: .mac, keys: keys)
            let phone = RelayChannel(url: url, role: .phone, keys: keys)
            defer { mac.cancel(); phone.cancel() }
            var atMac: [Data] = [], atPhone: [Data] = []
            mac.onMessage = { atMac.append($0) }
            phone.onMessage = { atPhone.append($0) }
            mac.start()
            phone.start()
            try await until { mac.isReady && phone.isReady }

            phone.send(Wire.Action.hello(device: "test phone", version: Wire.version))
            try await until { !atMac.isEmpty }
            guard case .hello(let device, _) = try JSONDecoder().decode(Wire.Action.self, from: atMac[0]) else {
                Issue.record("wrong action"); return
            }
            #expect(device == "test phone")

            // Bigger than the relay's per-message cap, so it goes in pieces.
            let big = Data((0..<3_000_000).map { UInt8($0 % 251) })
            mac.send(frame: big)
            try await until { !atPhone.isEmpty }
            #expect(atPhone.first == big)
        }

        @Test func peerLeavingIsNoticed() async throws {
            let keys = Pairing.fresh(service: "test").relayKeys
            let mac = RelayChannel(url: url, role: .mac, keys: keys)
            let phone = RelayChannel(url: url, role: .phone, keys: keys)
            defer { mac.cancel(); phone.cancel() }
            mac.start()
            phone.start()
            try await until { mac.isReady && phone.isReady }
            phone.cancel()
            try await until { !mac.isReady }
        }

        @Test func wrongKeyNeverMeets() async throws {
            let mac = RelayChannel(url: url, role: .mac, keys: Pairing.fresh(service: "a").relayKeys)
            let phone = RelayChannel(url: url, role: .phone, keys: Pairing.fresh(service: "b").relayKeys)
            defer { mac.cancel(); phone.cancel() }
            mac.start()
            phone.start()
            try await Task.sleep(for: .seconds(2))
            #expect(!mac.isReady && !phone.isReady)
        }

        private func until(_ done: () -> Bool) async throws {
            for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(50)) }
            try #require(done())
        }
    }
}
