import Foundation
import Testing
@testable import SIMCore
@testable import SIM

extension Sandboxed {
    /// Diagnostic events: batching, keeping unsent ones, the off switch, and what never leaves.
    @Suite struct EventsTests {
        /// Collects posted batches; `accept` decides whether the endpoint took them.
        final class Endpoint: @unchecked Sendable {
            private let lock = NSLock()
            private var bodies: [[String: Any]] = []
            var accept = true

            var posts: [[String: Any]] { lock.withLock { bodies } }
            var names: [String] {
                posts.flatMap { ($0["events"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String } }
            }

            func send(_ r: URLRequest) -> Bool {
                guard accept else { return false }
                let obj = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                lock.withLock { bodies.append(obj ?? [:]) }
                return true
            }
        }

        static let source = EventLog.Source(install: "00000000-0000-4000-8000-000000000000",
                                            app: "Test", version: "1.2.3", os: "macOS 14.0.0")

        static func store() -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("events-\(UUID().uuidString).json")
        }

        static func log(_ endpoint: Endpoint, store: URL? = nil, enabled: @escaping @Sendable () -> Bool = { true }) -> EventLog {
            EventLog(source: source, store: store, delay: .seconds(3600), enabled: enabled) { endpoint.send($0) }
        }

        @Test func postsABatchWithItsSource() async throws {
            let endpoint = Endpoint()
            let log = Self.log(endpoint)
            log.record("app.launch", ["installed": "true"])
            log.record("chats.found", ["count": "3"])
            await log.flush()
            let post = try #require(endpoint.posts.first)
            #expect(endpoint.posts.count == 1)
            #expect(post["install"] as? String == Self.source.install)
            #expect(post["version"] as? String == "1.2.3")
            #expect(endpoint.names == ["app.launch", "chats.found"])
            #expect(log.waiting.isEmpty)
        }

        @Test func unsentEventsSurviveARestartAndGoOutLater() async {
            let endpoint = Endpoint(), store = Self.store()
            defer { try? FileManager.default.removeItem(at: store) }
            endpoint.accept = false
            let first = Self.log(endpoint, store: store)
            first.record("update.swapped", ["to": "9.9.9"])
            await first.flush()
            #expect(first.waiting.count == 1)

            endpoint.accept = true
            let second = Self.log(endpoint, store: store)
            #expect(second.waiting.map(\.name) == ["update.swapped"])
            await second.flush()
            #expect(endpoint.names == ["update.swapped"])
            #expect(!FileManager.default.fileExists(atPath: store.path))
        }

        @Test func nothingIsRecordedOrSentWhenTurnedOff() async {
            let endpoint = Endpoint(), store = Self.store()
            defer { try? FileManager.default.removeItem(at: store) }
            let on = OSAllocatedFlag(true)
            let log = Self.log(endpoint, store: store) { on.value }
            log.record("app.launch")
            on.value = false
            log.record("app.quit")
            await log.flush()
            #expect(endpoint.posts.isEmpty)
            #expect(log.waiting.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: store.path))
        }

        @Test func largeBacklogsGoOutInBatchesAndOldestAreDropped() async {
            let endpoint = Endpoint()
            let log = Self.log(endpoint)
            for i in 0..<(EventLog.capacity + 50) { log.record("tick", ["i": String(i)]) }
            #expect(log.waiting.count == EventLog.capacity)
            #expect(log.waiting.first?.props["i"] == "50")
            await log.flush()
            #expect(endpoint.posts.count == EventLog.capacity / EventLog.batchSize)
            #expect(endpoint.names.count == EventLog.capacity)
        }

        @Test func valuesHideTheHomeFolderAndAreCutShort() {
            let scrubbed = EventLog.scrub("couldn't read \(NSHomeDirectory())/Documents/notes.txt")
            #expect(scrubbed == "couldn't read ~/Documents/notes.txt")
            #expect(!scrubbed.contains(NSUserName()))
            #expect((1...EventLog.valueLimit).contains(EventLog.scrub(String(repeating: "x", count: 5000)).count))
        }

        @Test func theAppRecordsNothingInTheSandbox() {
            Events.record("app.launch")
            #expect(!FileManager.default.fileExists(atPath: Paths.appSupport.appendingPathComponent("events.json").path))
        }
    }
}

/// A thread-safe Bool for tests.
final class OSAllocatedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag: Bool
    init(_ v: Bool) { flag = v }
    var value: Bool {
        get { lock.withLock { flag } }
        set { lock.withLock { flag = newValue } }
    }
}
