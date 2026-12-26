import Foundation
import Observation
import SIMCore

/// Each agent's MCP connections, shared by all of that agent's chats.
///
/// Status comes from a private agent process per agent that never gets a
/// message, so it leaves no transcript. They run only while the Connections
/// window is open.
@MainActor
@Observable
final class ConnectionStore {
    static let shared = ConnectionStore()

    /// One agent's list and how reading it went.
    struct Group {
        var servers: [MCPServer] = []
        var problem: String?
    }

    private(set) var groups: [BackendID: Group] = [:]
    private(set) var loading = false
    /// Actions in flight, by `key(agent, server)`.
    private(set) var working: Set<String> = []
    /// The server whose sign-in is waiting on the browser, by `key(agent, server)`.
    private(set) var signingIn: String?
    /// The page that sign-in is waiting on, to open again.
    private(set) var signInPage: URL?
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    /// Applied to each chat as it starts; chats start with every server on.
    private(set) var disabled: [BackendID: Set<String>] = [:]

    @ObservationIgnored private var probes: [BackendID: any AgentSession] = [:]
    @ObservationIgnored var windowOpen = false

    /// The agents shown, in `Backends` order.
    var agents: [any AgentBackend] { Backends.withToolServers }

    private init() {
        // Before connections were per agent, there was one list and it was Claude's.
        if let old = Paths.defaults.stringArray(forKey: "disabledConnections") {
            Paths.defaults.set(old, forKey: Self.key(for: .claude))
            Paths.defaults.removeObject(forKey: "disabledConnections")
        }
        for a in Backends.withToolServers {
            disabled[a.id] = Set(Paths.defaults.stringArray(forKey: Self.key(for: a.id)) ?? [])
        }
    }

    private static func key(for agent: BackendID) -> String { "disabledConnections.\(agent.rawValue)" }
    static func key(_ agent: BackendID, _ server: String) -> String { "\(agent.rawValue)/\(server)" }

    func isDisabled(_ agent: BackendID, _ server: String) -> Bool { disabled[agent]?.contains(server) == true }

    // MARK: Status

    /// Sends each browser connection's status and a tally of the rest, when either changes.
    private func report() {
        let all = groups.values.flatMap(\.servers)
        var props = Dictionary(grouping: all, by: \.status).mapValues { String($0.count) }
        let browsers = agents.compactMap { $0.toolServers?.browserServer }
        props["browser"] = all.first { browsers.contains($0.name) }?.status ?? "absent"
        guard props != reported else { return }
        reported = props
        Events.record("connections.status", props)
    }
    private var reported: [String: String] = [:]

    /// Keeps rereading for up to ten seconds while a server is still connecting.
    func refresh() async {
        if Paths.sandbox != nil { return }   // tests use staged servers, never a real agent
        loading = true
        defer { loading = false }
        for agent in agents { await refresh(agent) }
        report()
    }

    private func refresh(_ agent: any AgentBackend) async {
        let id = agent.id
        if probes[id]?.isRunning != true {
            guard windowOpen else { return }
            let link = agent.session { _ in }
            do {
                try link.start(SessionStart(cwd: FileManager.default.homeDirectoryForCurrentUser))
            } catch {
                groups[id, default: Group()].problem = "Couldn't start \(agent.name): \(error.localizedDescription)"
                return
            }
            probes[id] = link
            applyDisabled(to: link, agent: id)
        }
        for attempt in 0..<10 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
            guard let probe = probes[id] else { return }
            switch await probe.connections() {
            case .success(let list):
                groups[id] = Group(servers: list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
                if !list.contains(where: { $0.status == "pending" }) { return }
            case .failure(let e):
                groups[id, default: Group()].problem = e.message
                Events.record("connections.failed", ["reason": e.message])
                return
            }
        }
    }

    #if DEBUG
    func stage(_ list: [MCPServer], disabled off: Set<String> = [], for agent: BackendID = Backends.all[0].id) {
        groups = [agent: Group(servers: list)]
        disabled = [agent: off]
    }
    #endif

    func stop() {
        windowOpen = false
        probes.values.forEach { $0.stop() }
        probes = [:]
    }

    // MARK: Actions

    /// Turns off the disabled servers in an agent session that just started.
    func applyDisabled(to session: any AgentSession, agent: BackendID) {
        for name in disabled[agent] ?? [] { Task { _ = await session.setConnection(name, enabled: false) } }
    }

    func setEnabled(_ agent: BackendID, _ name: String, _ on: Bool) {
        if on { disabled[agent]?.remove(name) } else { disabled[agent, default: []].insert(name) }
        Paths.defaults.set((disabled[agent] ?? []).sorted(), forKey: Self.key(for: agent))
        run(agent, name) { await self.broadcast(agent) { await $0.setConnection(name, enabled: on) } }
    }

    func reconnect(_ agent: BackendID, _ name: String) {
        run(agent, name) { await self.broadcast(agent) { await $0.reconnect(name) } }
    }

    func signIn(_ agent: BackendID, _ name: String) {
        guard let config = Backends.get(agent).toolServers else { return }
        signingIn = Self.key(agent, name)
        signInPage = nil
        signInTask = run(agent, name) {
            let problem = await config.signIn(name) { url in
                Task { @MainActor in
                    self.signInPage = url
                    LinkOpener.openNow(url)
                }
            }
            self.signingIn = nil
            self.signInPage = nil
            _ = await self.broadcast(agent) { await $0.reconnect(name) }
            return problem
        }
    }

    func cancelSignIn() { signInTask?.cancel() }

    /// Open chats get it the next time they start.
    func add(_ agent: BackendID, name: String, target: String) async -> String? {
        let n = name.trimmingCharacters(in: .whitespaces), t = target.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !t.isEmpty else { return "Enter a name and a web address or command." }
        guard let config = Backends.get(agent).toolServers else { return nil }
        if let problem = await config.add(name: n, target: t) { return problem }
        restartProbe(agent)
        await refresh()
        return nil
    }

    func remove(_ agent: BackendID, _ name: String) {
        guard let config = Backends.get(agent).toolServers else { return }
        run(agent, name) {
            if let problem = await config.remove(name) { return problem }
            self.disabled[agent]?.remove(name)
            Paths.defaults.set((self.disabled[agent] ?? []).sorted(), forKey: Self.key(for: agent))
            self.restartProbe(agent)
            return nil
        }
    }

    /// Runs `change` on the agent's running chats and its status session. Returns the
    /// status session's error, if any.
    private func broadcast(_ agent: BackendID, _ change: @escaping @MainActor (any AgentSession) async -> String?) async -> String? {
        for chat in Chat.running where chat.agent.id == agent { Task { _ = await change(chat.link) } }
        guard let probe = probes[agent] else { return nil }
        return await change(probe)
    }

    @discardableResult
    private func run(_ agent: BackendID, _ name: String, _ action: @escaping () async -> String?) -> Task<Void, Never> {
        let k = Self.key(agent, name)
        working.insert(k)
        return Task {
            let error = await action()
            working.remove(k)
            await refresh()
            if let error { groups[agent, default: Group()].problem = error }
        }
    }

    /// Only a new process picks up configuration changes.
    private func restartProbe(_ agent: BackendID) {
        probes[agent]?.stop()
        probes[agent] = nil
    }
}
