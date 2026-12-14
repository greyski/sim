import Foundation
import Observation

/// The MCP connections shared by every chat.
///
/// Status comes from a private agent process that never gets a message, so
/// it leaves no transcript. It runs only while the Connections window is open.
@MainActor
@Observable
final class ConnectionStore {
    static let shared = ConnectionStore()

    private(set) var servers: [MCPServer] = []
    private(set) var loading = false
    var problem: String?
    /// Servers with an action in flight.
    private(set) var working: Set<String> = []
    /// Applied to each chat as it starts; chats start with every server on.
    private(set) var disabled: Set<String>

    @ObservationIgnored private var probe: AgentLink?
    @ObservationIgnored var windowOpen = false

    private static let key = "disabledConnections"

    private init() {
        disabled = Set(Paths.defaults.stringArray(forKey: Self.key) ?? [])
    }

    // MARK: Status

    /// Sends the browser connection's status and a tally of the rest, when either changes.
    private func report() {
        var props = Dictionary(grouping: servers, by: \.status).mapValues { String($0.count) }
        props["browser"] = servers.first { $0.name == Self.browserServer }?.status ?? "absent"
        guard props != reported else { return }
        reported = props
        Events.record("connections.status", props)
    }
    private var reported: [String: String] = [:]
    static let browserServer = "claude-in-chrome"

    /// Keeps rereading for up to ten seconds while a server is still connecting.
    func refresh() async {
        if Paths.sandbox != nil { return }   // tests use staged servers, never a real agent
        loading = true
        defer { loading = false }
        if probe?.isRunning != true {
            guard windowOpen else { return }
            let link = AgentLink { _ in }
            do {
                try link.start(cwd: FileManager.default.homeDirectoryForCurrentUser, resume: nil)
            } catch {
                problem = "Couldn't start the agent: \(error.localizedDescription)"
                return
            }
            probe = link
            applyDisabled(to: link)
        }
        for attempt in 0..<10 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
            guard let probe else { return }
            switch await probe.control(["subtype": "mcp_status"]) {
            case .ok(let json):
                servers = (MCPServer.list(from: json) ?? [])
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                problem = nil
                if !servers.contains(where: { $0.status == "pending" }) {
                    report()
                    return
                }
            case .failed(let message):
                problem = message
                Events.record("connections.failed", ["reason": message])
                return
            }
        }
    }

    #if DEBUG
    func stage(_ list: [MCPServer], disabled off: Set<String> = []) {
        servers = list
        disabled = off
    }
    #endif

    func stop() {
        windowOpen = false
        probe?.stop()
        probe = nil
    }

    // MARK: Actions

    /// Turns off the disabled servers in an agent that just started.
    func applyDisabled(to link: AgentLink) {
        for name in disabled { link.request(Self.toggleRequest(name, on: false)) }
    }

    func setEnabled(_ name: String, _ on: Bool) {
        if on { disabled.remove(name) } else { disabled.insert(name) }
        saveDisabled()
        run(name) { await self.broadcast(Self.toggleRequest(name, on: on)) }
    }

    func reconnect(_ name: String) {
        run(name) { await self.broadcast(Self.reconnectRequest(name)) }
    }

    /// Finishes in the browser.
    func signIn(_ name: String) {
        run(name) {
            let out = await Self.cli(["mcp", "login", name])
            _ = await self.broadcast(Self.reconnectRequest(name))
            return out.status == 0 ? nil : Self.firstLine(out.output) ?? "Sign-in didn't finish."
        }
    }

    private static func toggleRequest(_ name: String, on: Bool) -> [String: Any] {
        ["subtype": "mcp_toggle", "serverName": name, "enabled": on]
    }

    private static func reconnectRequest(_ name: String) -> [String: Any] {
        ["subtype": "mcp_reconnect", "serverName": name]
    }

    /// Sends to every running chat and the status process. Returns the status
    /// process's error, if any.
    private func broadcast(_ request: [String: Any]) async -> String? {
        for chat in Chat.running { chat.request(request) }
        if case .failed(let m) = await probe?.control(request) ?? .ok(Data()) { return m }
        return nil
    }

    private func saveDisabled() {
        Paths.defaults.set(disabled.sorted(), forKey: Self.key)
    }

    /// Adds at user scope; open chats see it on their next start. `target` is
    /// a URL or a command line.
    func add(name: String, target: String) async -> String? {
        let n = name.trimmingCharacters(in: .whitespaces), t = target.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !t.isEmpty else { return "Enter a name and a web address or command." }
        var args = ["mcp", "add", "--scope", "user"]
        if t.hasPrefix("http://") || t.hasPrefix("https://") {
            args += ["--transport", "http", n, t]
        } else {
            args += [n, "--"] + t.split(separator: " ").map(String.init)
        }
        let out = await Self.cli(args)
        guard out.status == 0 else { return Self.firstLine(out.output) ?? "Couldn't add \(n)." }
        restartProbe()
        await refresh()
        return nil
    }

    func remove(_ name: String) {
        run(name) {
            let out = await Self.cli(["mcp", "remove", "--scope", "user", name])
            guard out.status == 0 else { return Self.firstLine(out.output) ?? "Couldn't remove \(name)." }
            self.disabled.remove(name)
            self.saveDisabled()
            self.restartProbe()
            return nil
        }
    }

    private func run(_ name: String, _ action: @escaping () async -> String?) {
        working.insert(name)
        Task {
            let error = await action()
            working.remove(name)
            await refresh()
            if let error { problem = error }
        }
    }

    /// Only a new process picks up configuration changes.
    private func restartProbe() {
        probe?.stop()
        probe = nil
    }

    private static func firstLine(_ s: String) -> String? {
        s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    /// Runs the CLI; output is stdout and stderr combined.
    private static func cli(_ args: [String]) async -> (output: String, status: Int32) {
        let r = await AgentCLI.run(AgentCLI.quote(args), mergeStderr: true,
                                   cwd: FileManager.default.homeDirectoryForCurrentUser, timeout: 120)
        return (String(decoding: r.output, as: UTF8.self), r.status)
    }
}
