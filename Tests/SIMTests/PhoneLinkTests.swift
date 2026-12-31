import Foundation
import Network
import Testing
@testable import SIM

extension Sandboxed {
    @Suite struct PairingTests {
        /// A pairing link carries the key and any usable relay; without one, or with an
        /// unusable one, the phone uses the default relay.
        @Test(arguments: [(nil, nil), ("wss://relay.example.com/sim", "wss://relay.example.com/sim"),
                          ("https://example.com", nil)] as [(String?, String?)])
        func pairingLink(_ relay: String?, _ kept: String?) throws {
            var p = Pairing.fresh(service: "Studio Mac")
            p.relay = relay.flatMap(URL.init(string:))
            #expect(p.key.count == 32)
            #expect(p.url.absoluteString.contains("r=") == (relay != nil))
            let back = try #require(Pairing(url: p.url))
            #expect(back.service == p.service && back.key == p.key)
            #expect(back.relay?.absoluteString == kept)
            #expect(back.relayURL == kept.flatMap(URL.init(string:)) ?? Pairing.defaultRelay)
        }

        @Test(arguments: [
            "https://example.com/?n=a&k=b",
            "sim-pair://pair?n=Mac&k=short",
            "sim-pair://pair?k=" + String(repeating: "A", count: 43),
        ])
        func rejectsOtherLinks(_ link: String) throws {
            #expect(Pairing(url: try #require(URL(string: link))) == nil)
        }

        @Test func oldStoredPairingsDecode() throws {
            let json = #"{"service":"Mac","key":"\#(Data(repeating: 7, count: 32).base64EncodedString())"}"#
            let p = try JSONDecoder().decode(Pairing.self, from: Data(json.utf8))
            #expect(p.relay == nil && p.key.count == 32)
        }
    }

    @Suite struct WireTests {
        /// A message either way, Mac to phone or phone to Mac.
        enum Frame: Sendable {
            case update(Wire.Update), action(Wire.Action)

            func json() throws -> Data {
                let e = JSONEncoder()
                e.outputFormatting = .sortedKeys
                switch self {
                case .update(let u): return try e.encode(u)
                case .action(let a): return try e.encode(a)
                }
            }

            func decoded() throws -> Frame {
                switch self {
                case .update: .update(try JSONDecoder().decode(Wire.Update.self, from: json()))
                case .action: .action(try JSONDecoder().decode(Wire.Action.self, from: json()))
                }
            }
        }

        /// Each message decodes to the same case with the same values.
        @Test(arguments: [
            Frame.update(.tail(chat: "c", from: 2, lines: [Wire.Line(id: "1", kind: .step, text: "Reading")])),
            .update(.usage(UsageLimits(windows: [.init(kind: "five_hour", used: 0.02, resets: Date(timeIntervalSince1970: 1_797_238_200),
                                                       status: "allowed")]))),
            .action(.send(chat: "c", text: "hi")),
            .action(.message(chat: "c", text: "look", shown: nil, files: [Wire.Attachment(name: "a.jpg", data: Data([1, 2, 3]))])),
            .action(.hello(device: "phone", version: Wire.version)),
            .action(.ping), .update(.pong),
        ])
        func wireRoundTrips(_ frame: Frame) throws {
            #expect(try frame.decoded().json() == frame.json())
        }

        /// A phone message's line names its files, never where the Mac saved them.
        @Test func phoneLinesShowFileNames() throws {
            let photo = Wire.Attachment(name: "Photo.jpg", data: Data())
            #expect(PhoneBridge.shown("hi", shown: nil, files: []) == nil)
            #expect(PhoneBridge.shown("long paste", shown: "[Pasted text #1]", files: []) == "[Pasted text #1]")
            let line = try #require(PhoneBridge.shown("look", shown: nil, files: [photo]))
            #expect(line.hasPrefix("look") && line.contains("Photo.jpg") && !line.contains("/"))
            let alone = try #require(PhoneBridge.shown("", shown: nil, files: [photo]))
            #expect(alone.contains("Photo.jpg") && !alone.contains("/") && !alone.hasPrefix("\n"))
        }

        /// Fields added after version 1 are optional, so a phone can read a Mac from before them.
        @Test func buddiesFromOlderMacsDecode() throws {
            let old = Data(#"{"id":"a","screenName":"S","title":"T","group":"G","online":true,"busy":false,"tint":"sky","icon":"robot"}"#.utf8)
            let b = try JSONDecoder().decode(Wire.Buddy.self, from: old)
            #expect(b.wall == nil && b.elsewhere == nil && b.agent == nil && b.signedOut == nil)
        }

        /// A phone from before agents could be picked still starts chats, on the Mac's pick.
        @Test func newChatWithoutAnAgentDecodes() throws {
            let old = Data(#"{"newChat":{"request":"r","text":"hi","files":[]}}"#.utf8)
            guard case .newChat(_, let text, _, _, _, let agent) = try JSONDecoder().decode(Wire.Action.self, from: old) else {
                Issue.record("wrong case"); return
            }
            #expect(text == "hi" && agent == nil)
        }

        /// A capability added by a newer Mac reaches an older phone as a plain string.
        @Test func agentInfoKeepsUnknownCapabilities() throws {
            let json = Data(#"{"groups":[],"agents":[{"id":"x","name":"X","signedIn":false,"capabilities":["mcp","teleport"]}]}"#.utf8)
            let s = try JSONDecoder().decode(Wire.Settings.self, from: json)
            #expect(s.agents?.first?.capabilities == ["mcp", "teleport"])
            #expect(s.agents?.first?.signedIn == false)
        }

        @Test(arguments: [("photo.jpg", "photo.jpg"), ("../../etc/passwd", "passwd"), (".hidden", "hidden"),
                          ("a:b.txt", "a-b.txt"), ("", "file"), ("/", "file")])
        func attachmentNamesAreSafe(_ name: String, _ safe: String) {
            #expect(Wire.Attachment(name: name, data: Data()).safeName == safe)
        }

        @Test func savesPhoneFilesUnderUniqueNames() throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let urls = try #require(PhoneBridge.save([Wire.Attachment(name: "IMG.jpg", data: Data([1])),
                                                       Wire.Attachment(name: "IMG.jpg", data: Data([2]))], in: root))
            #expect(urls.map(\.lastPathComponent) == ["IMG.jpg", "IMG 2.jpg"])
            #expect(urls.allSatisfy { $0.path.hasPrefix(root.path) })
            #expect(try Data(contentsOf: urls[1]) == Data([2]))
        }

        @Test func refusesFilesOverTheLimit() {
            let big = Wire.Attachment(name: "big.bin", data: Data(count: Wire.Attachment.maxTotal + 1))
            #expect(PhoneBridge.save([big], in: FileManager.default.temporaryDirectory) == nil)
        }

        /// Every later build must read the version message, and a phone that predates
        /// `features` must skip it, not fail on the frames after it.
        @Test(arguments: [(Wire.Update.version(7), #"{"version":{"_0":7}}"#),
                          (.features([Wire.Feature.attachments]), #"{"features":{"_0":["attachments"]}}"#)])
        func encodingIsStable(_ update: Wire.Update, _ json: String) throws {
            #expect(String(decoding: try JSONEncoder().encode(update), as: UTF8.self) == json)
        }

        /// A hello from a build before versions, or from a newer one, still decodes.
        @Test(arguments: [(#"{"hello":{"device":"phone"}}"#, nil), (#"{"hello":{"device":"phone","version":9}}"#, 9)]
              as [(String, Int?)])
        func hellosFromOtherBuildsDecode(_ json: String, _ version: Int?) throws {
            guard case .hello(let device, let v) = try JSONDecoder().decode(Wire.Action.self, from: Data(json.utf8)) else {
                Issue.record("wrong case"); return
            }
            #expect(device == "phone" && v == version)
        }

        /// Matching versions are fine; otherwise the problem depends only on which side is behind.
        @Test func versionProblemNamesTheSideToUpdate() throws {
            #expect(Wire.versionProblem(mac: 2, phone: 2) == nil)
            let macBehind = try #require(Wire.versionProblem(mac: 1, phone: 2))
            let phoneBehind = try #require(Wire.versionProblem(mac: 3, phone: 2))
            #expect(Wire.versionProblem(mac: 1, phone: 9) == macBehind)
            #expect(Wire.versionProblem(mac: 9, phone: 2) == phoneBehind)
            #expect(macBehind != phoneBehind)
        }
    }

    /// A real TLS connection over loopback with the shared key, and one without it.
    @Suite(.serialized) @MainActor struct ChannelTests {
        @Test func pairedPeersExchangeMessages() async throws {
            let p = Pairing.fresh(service: "test")
            let got = try await echo(server: p, client: p)
            #expect(got == "pong")
        }

        @Test func wrongKeyIsRefused() async throws {
            let got = try await echo(server: Pairing.fresh(service: "test"), client: Pairing.fresh(service: "test"))
            #expect(got == nil)
        }

        /// Client sends "ping"; the server answers "pong". Returns what the client got.
        private func echo(server: Pairing, client: Pairing) async throws -> String? {
            let listener = try NWListener(using: server.parameters(), on: .any)
            var serverSide: WireChannel?
            listener.newConnectionHandler = { c in
                MainActor.assumeIsolated {
                    let ch = WireChannel(c)
                    ch.onMessage = { d in if String(decoding: d, as: UTF8.self) == "\"ping\"" { ch.send("pong") } }
                    ch.start()
                    serverSide = ch
                }
            }
            var ready = false
            listener.stateUpdateHandler = { s in MainActor.assumeIsolated { if case .ready = s { ready = true } } }
            listener.start(queue: .main)
            defer { listener.cancel(); serverSide?.cancel() }
            for _ in 0..<100 where !ready { try await Task.sleep(for: .milliseconds(20)) }
            let port = try #require(listener.port)

            let ch = WireChannel(NWConnection(host: "127.0.0.1", port: port, using: client.parameters()))
            defer { ch.cancel() }
            var reply: String?
            ch.onMessage = { reply = try? JSONDecoder().decode(String.self, from: $0) }
            var closed = false
            ch.onState = {
                switch $0 {
                case .ready: ch.send("ping")
                case .failed, .cancelled: closed = true
                default: break
                }
            }
            ch.start()
            for _ in 0..<100 where reply == nil && !closed { try await Task.sleep(for: .milliseconds(30)) }
            return reply
        }
    }
}
