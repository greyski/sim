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
