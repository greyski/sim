import Foundation
import os
import Testing
import SIMCore
@testable import SIM

/// A second agent that only exists in tests, to prove the app reaches agents
/// through `AgentBackend` alone.
struct FakeBackend: AgentBackend {
    /// What the fake was asked to do, shared by every copy.
    final class Record: Sendable {
        let asks = OSAllocatedUnfairLock<[String]>(initialState: [])
        let deletes = OSAllocatedUnfairLock<[String]>(initialState: [])
        let sends = OSAllocatedUnfairLock<[String]>(initialState: [])
    }

    let id: BackendID
    let name = "Fake"
    let icon = "robot"
    let capabilities: Set<AgentCapability>
    let memory: (any AgentMemory)? = nil
    let record = Record()
    var history: any HistoryStore { FakeHistory(backend: id, record: record) }
    let registry: (any LiveRegistry)? = nil
    @MainActor var auth: any AgentAuth { FakeAuth.shared }
    let toolServers: (any ToolServerConfig)? = nil
    let cliFolders: [String] = []
    let scrubbedEnvPrefixes: [String] = []
    let models = [AgentModel(alias: "small", label: "Small"), AgentModel(alias: "big", label: "Big")]
    func modelLabel(id: String) -> String { id.capitalized }
    func spinnerVerbs() -> [String]? { nil }

    @MainActor func session(onEvent: @escaping (AgentEvent) -> Void) -> any AgentSession {
        FakeSession(record: record, onEvent: onEvent)
    }
    func ask(system: String, input: String, model: HelperModel, timeout: TimeInterval) async -> String? {
        record.asks.withLock { $0.append(input) }
        return "reply"
    }
    func side(_ message: String, system: String, sessionId: String, cwd: URL) async -> String? { nil }

    /// Registered once per id; ids are unique per test so suites don't share state.
    static func make(_ capabilities: Set<AgentCapability> = [], id: String = "fake-\(UUID().uuidString)") -> FakeBackend {
        let b = FakeBackend(id: BackendID(rawValue: id), capabilities: capabilities)
        Backends.register(b)
        return b
    }

    func buddy(_ id: String = UUID().uuidString) -> Buddy {
        Buddy(id: id, path: URL(fileURLWithPath: "/tmp/fake/\(id)"), title: "Fake chat", cwd: "/tmp",
              modified: Date(), backend: self.id)
    }
}

struct FakeHistory: HistoryStore {
    let backend: BackendID
    let record: FakeBackend.Record
    func scan() -> [Buddy] { [] }
    func folderState() -> String { "empty" }
    func load(_ b: Buddy) -> [ChatLine] { [] }
    func delete(_ b: Buddy, permanently: Bool) -> DeleteResult {
        record.deletes.withLock { $0.append(b.id) }
        return DeleteResult(removed: true)
    }
    func lastModel(_ b: Buddy) -> String? { nil }
    func defaultModel(recent: Buddy?) -> String? { nil }
}

@MainActor @Observable
final class FakeAuth: AgentAuth {
    static let shared = FakeAuth()
    var state = AgentAuthState.signedIn
    var account: String? = nil
    var message: String? = nil
    var loginURL: URL? = nil
    var savedAccount: String? = nil
    var form = SignOnForm()
    func check() {}
    func signOn(email: String, plan: String?) {}
    func cancelSignOn() {}
    func signOff() {}
    func reportAuthError() {}
}

final class FakeSession: AgentSession {
    let record: FakeBackend.Record
    /// Plays the agent's side: events sent here reach the chat.
    let onEvent: (AgentEvent) -> Void
    init(record: FakeBackend.Record, onEvent: @escaping (AgentEvent) -> Void = { _ in }) {
        self.record = record
        self.onEvent = onEvent
    }
    var isRunning = false
    func start(_ start: SessionStart) throws { isRunning = true }
    func send(_ input: AgentInput) -> String {
        record.sends.withLock { $0.append(input.text) }
        return UUID().uuidString
    }
    func interrupt() {}
    func stop() { isRunning = false }
    func rename(_ name: String) {}
    func setModel(_ alias: String?) async -> ModelSwitch { .needsRestart }
    func enableRemoteControl() async -> String? { "Not supported." }
    func connections() async -> Result<[MCPServer], ConnectionError> { .success([]) }
    func setConnection(_ name: String, enabled: Bool) async -> String? { nil }
    func reconnect(_ name: String) async -> String? { nil }
}

extension Sandboxed {
    @Suite @MainActor struct BackendSeamTests {
        @Test func lookupFindsTheAgentAndFallsBackForUnknownIds() {
            let fake = FakeBackend.make()
            #expect(Backends.get(fake.id).name == "Fake")
            #expect(Backends.get(BackendID(rawValue: "nobody")).id == Backends.all[0].id)
            #expect(!Backends.all.contains { $0.id == fake.id })
        }

        @Test func aChatRunsOnItsBuddysAgent() {
            let fake = FakeBackend.make()
            let chat = Chat(ref: IMRef(key: "new:97:seam-\(UUID().uuidString)", agent: fake.id))
            #expect(chat.agent.id == fake.id)
            #expect(chat.link is FakeSession)
        }

        @Test func memoryCapabilityFollowsTheMemoryStore() {
            let fake = FakeBackend.make([.memory, .steer])
            #expect(!fake.can(.memory))
            #expect(fake.can(.steer))
            #expect(Backends.get(.claude).can(.memory))
            #expect(!Backends.info(fake).capabilities.contains(AgentCapability.memory.rawValue))
            #expect(Backends.info(fake).models == fake.models)
        }

        @Test func deleteWithSummarySkipsTheSummaryWithoutMemory() async {
            let fake = FakeBackend.make()
            let b = fake.buddy()
            #expect(await AppState.shared.deleteWithSummary(b) == nil)
            #expect(fake.record.asks.withLock { $0 }.isEmpty)
            #expect(fake.record.deletes.withLock { $0 } == [b.id])
        }

        @Test func modelsAreThisAgentsOwn() {
            let fake = FakeBackend.make()
            #expect(Models.label("big", on: fake) == "Big")
            #expect(Models.label(nil, on: fake) == "Default")
            #expect(Models.fallback(for: fake.id) == nil)
            #expect(Models.resolved("small", on: fake.id) == "small")
        }

        @Test func claudeMemoryWritesANoteAndIndexesIt() throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mem-\(UUID().uuidString)/proj")
            let b = Buddy(id: "x", path: dir.appendingPathComponent("x.jsonl"), title: "Plan trip", cwd: nil,
                          modified: Date(), backend: .claude)
            let memory = ClaudeMemory()
            let reply = "```\n---\nname: Trip Plan!\ndescription: where we go\nmetadata:\n  type: project\n---\n\n- Napa\n```"
            #expect(memory.save(reply, title: b.title, for: b) == nil)
            let folder = dir.appendingPathComponent("memory")
            #expect(try String(contentsOf: folder.appendingPathComponent("trip-plan.md"), encoding: .utf8).contains("- Napa"))
            #expect(try String(contentsOf: folder.appendingPathComponent("MEMORY.md"), encoding: .utf8)
                .contains("- [Plan trip](trip-plan.md) — where we go"))
            #expect(memory.save(reply, title: b.title, for: b) == nil)
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("trip-plan-2.md").path))
            #expect(memory.save("no frontmatter", title: b.title, for: b) != nil)
        }
    }
}
