import Foundation
import SIMCore

/// How capable a helper prompt's model should be: quick for routing, names and
/// titles; strong for summaries.
enum HelperModel: Sendable { case quick, strong }

/// One agent SIM can drive: live chats, saved history and one-off helpers.
/// Helpers always run on the chat's own agent and are never shown as chats.
protocol AgentBackend: Sendable {
    var id: BackendID { get }
    /// What the person sees, like "Claude".
    var name: String { get }
    var history: any HistoryStore { get }
    var registry: (any LiveRegistry)? { get }

    @MainActor func session(onEvent: @escaping (AgentEvent) -> Void) -> any AgentSession
    /// A single unsaved prompt with no tools. Nil on failure.
    func ask(system: String, input: String, model: HelperModel, timeout: TimeInterval) async -> String?
    /// Answers `message` from an unsaved copy of the session that can only look,
    /// never write or run anything. Nil on failure.
    func side(_ message: String, system: String, sessionId: String, cwd: URL) async -> String?
    /// Where notes the agent reads in later chats about the same folder are kept.
    func memoryFolder(_ b: Buddy) -> URL
}

extension AgentBackend {
    func ask(system: String, input: String, model: HelperModel = .quick, timeout: TimeInterval = 300) async -> String? {
        await ask(system: system, input: input, model: model, timeout: timeout)
    }
}

/// Every agent SIM drives.
enum Backends {
    static let all: [any AgentBackend] = [ClaudeBackend()]

    /// Ids come from the registered history stores, so one always matches.
    static func get(_ id: BackendID) -> any AgentBackend {
        all.first { $0.id == id } ?? all[0]
    }

    /// The agent a new chat starts on.
    static var preferred: any AgentBackend { all[0] }

    /// Every agent's chats, most recent first.
    static func scan() -> [Buddy] {
        all.flatMap { $0.history.scan() }.sorted { $0.modified > $1.modified }
    }

    /// Why a scan found nothing, per agent.
    static func folderState() -> String {
        all.map { $0.history.folderState() }.joined(separator: ",")
    }

    static func live() -> [LiveSession] { all.compactMap(\.registry).flatMap { $0.live() } }
}
