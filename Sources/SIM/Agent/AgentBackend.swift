import Foundation
import os
import SIMCore

/// How capable a helper prompt's model should be: quick for routing, names and
/// titles; strong for summaries.
enum HelperModel: Sendable { case quick, strong }

enum AgentAuthState: Equatable { case unknown, signedIn, signedOut, signingIn }

/// What an agent's sign-on asks for, so the Agents window can show its form.
struct SignOnForm {
    /// Asks for an optional account email to prefill the login.
    var asksEmail = false
    /// Ways to pay or log in, like a subscription versus API billing, by (id, label).
    /// The first is the default; empty shows no choice.
    var plans: [(id: String, label: String)] = []
}

/// An agent's sign-in, driven by its CLI. SIM has no account of its own; these
/// are the accounts its chats run on.
@MainActor
protocol AgentAuth: AnyObject, Observable {
    var state: AgentAuthState { get }
    /// The signed-in email.
    var account: String? { get }
    /// Status or error text for the Agents window.
    var message: String? { get }
    /// In case the browser didn't open.
    var loginURL: URL? { get }
    /// The email last used, to prefill the form.
    var savedAccount: String? { get }
    var form: SignOnForm { get }
    func check()
    /// Finishes in the browser. `plan` is one of `form.plans`' ids, or nil.
    func signOn(email: String, plan: String?)
    func cancelSignOn()
    /// Signs the CLI itself out, everywhere it's used on this Mac.
    func signOff()
    /// A turn failed on authentication: signs out only if the CLI confirms the login ended.
    func reportAuthError()
}

/// One agent SIM can drive: live chats, saved history and one-off helpers.
/// Helpers always run on the chat's own agent and are never shown as chats.
///
/// Sessions must run fully automatic: SIM has no way to approve a tool call
/// mid-turn, so an agent that asks permission would stall.
protocol AgentBackend: Sendable {
    var id: BackendID { get }
    /// What the person sees, like "Claude".
    var name: String { get }
    /// Its mark, drawn as a one-color `Silhouette` in its chats' model pill and in pickers.
    var icon: String { get }
    var capabilities: Set<AgentCapability> { get }
    var history: any HistoryStore { get }
    var registry: (any LiveRegistry)? { get }

    /// The account behind it, connected and disconnected from the Agents window.
    @MainActor var auth: any AgentAuth { get }
    /// Its tool server setup, when it manages tool servers (MCP) itself.
    var toolServers: (any ToolServerConfig)? { get }
    /// Extra folders its CLI may be installed in, searched before the system ones.
    var cliFolders: [String] { get }
    /// Environment variables (by prefix) a parent session of this CLI sets, removed before starting one.
    var scrubbedEnvPrefixes: [String] { get }
    /// Model families to pick from, by the alias the CLI takes.
    var models: [AgentModel] { get }
    /// A full model id (or alias) as a short name, like "Opus 5.5".
    func modelLabel(id: String) -> String
    /// The CLI command that gives its remote access a one-time OK in Terminal, when it has remote access.
    var remoteControlSetup: String? { get }
    /// Its own progress verbs ("Pondering"), if it has any; slow, so called off the main thread.
    func spinnerVerbs() -> [String]?

    @MainActor func session(onEvent: @escaping (AgentEvent) -> Void) -> any AgentSession
    /// A single unsaved prompt with no tools. Nil on failure.
    func ask(system: String, input: String, model: HelperModel, timeout: TimeInterval) async -> String?
    /// Answers `message` from an unsaved copy of the session that can only look,
    /// never write or run anything. Nil on failure.
    func side(_ message: String, system: String, sessionId: String, cwd: URL) async -> String?
    /// Notes it reads in later chats about the same folder, when it keeps any.
    var memory: (any AgentMemory)? { get }
}

/// An agent's notes for later chats. Delete with Summary asks the agent for one
/// in `format`, then hands the reply to `save`.
protocol AgentMemory: Sendable {
    /// How the summary reply must be laid out, appended to the summary instructions.
    var format: String { get }
    /// Saves `reply` for later chats in `b`'s folder. Returns an error message, or nil.
    func save(_ reply: String, title: String, for b: Buddy) -> String?
}

extension AgentBackend {
    /// Signed in, or not known yet. Chats on a signed-out agent are read-only.
    @MainActor var signedIn: Bool { [.signedIn, .unknown].contains(auth.state) }

    /// Whether it can do `c`; `.memory` follows `memory`, so the two can't disagree.
    func can(_ c: AgentCapability) -> Bool { c == .memory ? memory != nil : capabilities.contains(c) }

    func ask(system: String, input: String, model: HelperModel = .quick, timeout: TimeInterval = 300) async -> String? {
        await ask(system: system, input: input, model: model, timeout: timeout)
    }
}

/// Every agent SIM drives.
enum Backends {
    static let all: [any AgentBackend] = [ClaudeBackend()]

    #if DEBUG
    /// Test doubles: found by `get`, never listed in `all`, so suites running
    /// alongside don't see them.
    static let doubles = OSAllocatedUnfairLock<[any AgentBackend]>(initialState: [])

    static func register(_ b: any AgentBackend) {
        doubles.withLock { if !$0.contains(where: { $0.id == b.id }) { $0.append(b) } }
    }
    #endif

    /// Ids come from the registered history stores, so one always matches.
    static func get(_ id: BackendID) -> any AgentBackend {
        #if DEBUG
        if let double = doubles.withLock({ $0.first { $0.id == id } }) { return double }
        #endif
        return all.first { $0.id == id } ?? all[0]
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
        return all.sorted { a, _ in a.id == first }.map(info)
    }

    @MainActor static func info(_ b: any AgentBackend) -> AgentInfo {
        AgentInfo(id: b.id.rawValue, name: b.name, signedIn: b.signedIn,
                  capabilities: AgentCapability.allCases.filter(b.can).map(\.rawValue),
                  icon: b.icon, models: b.models, defaultModel: Models.fallback(for: b.id) ?? "")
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
