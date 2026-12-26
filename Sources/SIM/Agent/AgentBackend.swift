import Foundation
import SIMCore

/// How capable a helper prompt's model should be: quick for routing, names and
/// titles; strong for summaries.
enum HelperModel: Sendable { case quick, strong }

/// One agent SIM can drive: live chats, saved history and one-off helpers.
/// Helpers always run on the chat's own agent and are never shown as chats.
/// An agent's sign-in, driven by its CLI. SIM has no account of its own; these
/// are the subscriptions its chats run on.
@MainActor
protocol AgentAuth: AnyObject, Observable {
    var state: Auth.State { get }
    /// The signed-in email.
    var account: String? { get }
    /// Status or error text for the Agents window.
    var message: String? { get }
    /// In case the browser didn't open.
    var loginURL: URL? { get }
    /// The email last used, to prefill the form.
    var savedAccount: String? { get }
    func check()
    /// Finishes in the browser. `apiBilling` picks pay-as-you-go over a subscription.
    func signOn(email: String, console apiBilling: Bool)
    func cancelSignOn()
    /// Signs the CLI itself out, everywhere it's used on this Mac.
    func signOff()
}

protocol AgentBackend: Sendable {
    var id: BackendID { get }
    /// What the person sees, like "Claude".
    var name: String { get }
    /// Its mark, drawn as a one-color `Silhouette` in its chats' model pill and in pickers.
    var icon: String { get }
    var capabilities: Set<AgentCapability> { get }
    var history: any HistoryStore { get }
    var registry: (any LiveRegistry)? { get }

    /// Signed in, or not known yet. Chats on a signed-out agent are read-only.
    @MainActor var signedIn: Bool { get }
    /// The account behind it, connected and disconnected from the Agents window.
    @MainActor var auth: any AgentAuth { get }
    /// Its tool server setup, when it manages tool servers (MCP) itself.
    var toolServers: (any ToolServerConfig)? { get }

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

    /// The agent a new chat starts on when it can't ask: the last one picked if it's
    /// still signed in, else the first signed-in one. Nil when none is signed in.
    @MainActor static var forNewChat: (any AgentBackend)? {
        let ready = all.filter(\.signedIn)
        let last = Paths.defaults.string(forKey: lastPickKey).map(BackendID.init(rawValue:))
        return ready.first { $0.id == last } ?? ready.first
    }

    /// Remembers the agent picked for a new chat, to offer it first next time.
    @MainActor static func picked(_ id: BackendID) { Paths.defaults.set(id.rawValue, forKey: lastPickKey) }

    private static let lastPickKey = "lastAgent"

    /// The agents that manage tool servers themselves, for the Connections window.
    static var withToolServers: [any AgentBackend] { all.filter { $0.toolServers != nil } }

    /// For the phone, the one new chats start on first.
    @MainActor static var info: [AgentInfo] {
        let first = forNewChat?.id
        return all.sorted { a, _ in a.id == first }.map {
            AgentInfo(id: $0.id.rawValue, name: $0.name, signedIn: $0.signedIn,
                      capabilities: AgentCapability.allCases.filter($0.capabilities.contains).map(\.rawValue),
                      icon: $0.icon)
        }
    }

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
