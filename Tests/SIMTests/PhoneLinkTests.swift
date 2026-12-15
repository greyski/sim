import Foundation
import Network
import Testing
@testable import SIM

extension Sandboxed {
    @Suite struct PairingTests {
        @Test func linkRoundTrips() {
            let p = Pairing.fresh(service: "Studio Mac")
            #expect(p.key.count == 32)
            #expect(Pairing(url: p.url) == p)
        }

        @Test(arguments: [
            "https://example.com/?n=a&k=b",
            "sim-pair://pair?n=Mac&k=short",
            "sim-pair://pair?k=" + String(repeating: "A", count: 43),
        ])
        func rejectsOtherLinks(_ link: String) throws {
            #expect(Pairing(url: try #require(URL(string: link))) == nil)
        }

        @Test func freshKeysDiffer() {
            #expect(Pairing.fresh(service: "M").key != Pairing.fresh(service: "M").key)
        }
    }

    @Suite struct WireTests {
        @Test func updatesRoundTrip() throws {
            let u = Wire.Update.tail(chat: "c", from: 2, lines: [Wire.Line(id: "1", kind: .step, text: "Reading")])
            let back = try JSONDecoder().decode(Wire.Update.self, from: JSONEncoder().encode(u))
            guard case .tail(let chat, let from, let lines) = back else { Issue.record("wrong case"); return }
            #expect(chat == "c" && from == 2 && lines.first?.kind == .step)
        }

        @Test func actionsRoundTrip() throws {
            let a = Wire.Action.send(chat: "c", text: "hi")
            let back = try JSONDecoder().decode(Wire.Action.self, from: JSONEncoder().encode(a))
            guard case .send(let chat, let text) = back else { Issue.record("wrong case"); return }
            #expect(chat == "c" && text == "hi")
        }

        @Test func filesRoundTrip() throws {
            let a = Wire.Action.message(chat: "c", text: "look", shown: nil, files: [Wire.Attachment(name: "a.jpg", data: Data([1, 2, 3]))])
            let back = try JSONDecoder().decode(Wire.Action.self, from: JSONEncoder().encode(a))
            guard case .message(let chat, let text, let shown, let files) = back else { Issue.record("wrong case"); return }
            #expect(chat == "c" && text == "look" && shown == nil && files == [Wire.Attachment(name: "a.jpg", data: Data([1, 2, 3]))])
        }

        /// A phone message's line names its files, never where the Mac saved them.
        @Test func phoneLinesShowFileNames() {
            let photo = Wire.Attachment(name: "Photo.jpg", data: Data())
            #expect(PhoneBridge.shown("hi", shown: nil, files: []) == nil)
            #expect(PhoneBridge.shown("long paste", shown: "[Pasted text #1]", files: []) == "[Pasted text #1]")
            #expect(PhoneBridge.shown("look", shown: nil, files: [photo]) == "look\n\nAttached:\n- Photo.jpg")
            #expect(PhoneBridge.shown("", shown: nil, files: [photo]) == "Attached:\n- Photo.jpg")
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

        /// A phone that predates `features` must skip it, not fail on the frames after it.
        @Test func featuresAreAnUpdateOldPhonesCanSkip() throws {
            let u = String(decoding: try JSONEncoder().encode(Wire.Update.features([Wire.Feature.attachments])), as: UTF8.self)
            #expect(u == #"{"features":{"_0":["attachments"]}}"#)
        }

        @Test func helloCarriesVersion() throws {
            let a = Wire.Action.hello(device: "phone", version: Wire.version)
            let back = try JSONDecoder().decode(Wire.Action.self, from: JSONEncoder().encode(a))
            guard case .hello(let device, let version) = back else { Issue.record("wrong case"); return }
            #expect(device == "phone" && version == Wire.version)
        }

        @Test func helloFromBeforeVersionsDecodes() throws {
            let old = Data(#"{"hello":{"device":"phone"}}"#.utf8)
            guard case .hello(_, let version) = try JSONDecoder().decode(Wire.Action.self, from: old) else {
                Issue.record("wrong case"); return
            }
            #expect(version == nil)
        }

        /// The version messages must stay readable by every later build.
        @Test func versionMessagesKeepTheirShape() throws {
            let u = String(decoding: try JSONEncoder().encode(Wire.Update.version(7)), as: UTF8.self)
            #expect(u == #"{"version":{"_0":7}}"#)
            let future = Data(#"{"hello":{"device":"phone","version":9}}"#.utf8)
            guard case .hello(_, let v) = try JSONDecoder().decode(Wire.Action.self, from: future) else {
                Issue.record("wrong case"); return
            }
            #expect(v == 9)
        }

        @Test func versionProblemNamesTheSideToUpdate() throws {
            #expect(Wire.versionProblem(mac: 2, phone: 2) == nil)
            let mac = try #require(Wire.versionProblem(mac: 1, phone: 2))
            #expect(mac.contains("Mac is out of date"))
            let phone = try #require(Wire.versionProblem(mac: 3, phone: 2))
            #expect(phone.contains("iPhone"))
            #expect(mac != phone)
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
