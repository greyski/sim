import Foundation
import Observation

/// The app-wide MCP connections every chat shares: the servers configured
/// for all folders, account connectors and the browser connection.
///
/// - Status comes from a private agent process (no message is ever sent, so
///   no transcript is made) that runs while the Connections window is open.
/// - Turning a server off is remembered in `disabled` and applied to every
///   open chat at once and to each chat as it starts (all chats start with
///   Chrome turned on, so Chrome is switched off the same way).
/// - Reconnect runs in every open chat. Adding and removing go through
///   `claude mcp add/remove` at user scope; chats already open pick up an
///   added server the next time they start.
/// - Main-actor only.
@MainActor
@Observable
final class ConnectionStore {
    static let shared = ConnectionStore()

    private(set) var servers: [MCPServer] = []
    private(set) var loading = false
    /// The last failure, shown under the list.
    var problem: String?
    /// Servers with an action in flight.
    private(set) var working: Set<String> = []
    /// Servers turned off for all chats.
    private(set) var disabled: Set<String>

    @ObservationIgnored private var probe: AgentLink?

    private static let key = "disabledConnections"

    private init() {
        disabled = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
    }

    // MARK: Status

    /// Starts the status process if needed and rereads the list; keeps
    /// rereading (up to ten seconds) while a server is still connecting.
    func refresh() async {
        if Paths.sandbox != nil { return }   // tests use staged servers, never a real agent
        loading = true
        defer { loading = false }
        if probe?.isRunning != true {
            let link = AgentLink { _ in }
            do {
                try link.start(cwd: FileManager.default.homeDirectoryForCurrentUser, resume: nil)
            } catch {
                problem = "Couldn't start the agent: \(error.localizedDescription)"
                return
            }
            probe = link
            for name in disabled { link.request(["subtype": "mcp_toggle", "serverName": name, "enabled": false]) }
        }
        for attempt in 0..<10 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
            guard let probe else { return }
            switch await probe.control(["subtype": "mcp_status"]) {
            case .ok(let json):
                servers = (MCPServer.list(from: json) ?? [])
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                problem = nil
                if !servers.contains(where: { $0.status == "pending" }) { return }
            case .failed(let message):
                problem = message
                return
            }
        }
    }

    #if DEBUG
    /// Shows fixed servers, for tests and previews.
    func stage(_ list: [MCPServer], disabled off: Set<String> = []) {
        servers = list
        disabled = off
    }
    #endif

    /// Stops the status process (the Connections window closed).
    func stop() {
        probe?.stop()
        probe = nil
    }

    // MARK: Actions

    /// Turns a server on or off for every chat, open and future.
    func setEnabled(_ name: String, _ on: Bool) {
        if on { disabled.remove(name) } else { disabled.insert(name) }
        UserDefaults.standard.set(disabled.sorted(), forKey: Self.key)
        let request: [String: Any] = ["subtype": "mcp_toggle", "serverName": name, "enabled": on]
        run(name) {
            for chat in Chat.running { chat.request(request) }
            if case .failed(let m) = await self.probe?.control(request) ?? .ok(Data()) { return m }
            return nil
        }
    }

    /// Reconnects a server in every open chat.
    func reconnect(_ name: String) {
        let request: [String: Any] = ["subtype": "mcp_reconnect", "serverName": name]
        run(name) {
            for chat in Chat.running { chat.request(request) }
            if case .failed(let m) = await self.probe?.control(request) ?? .ok(Data()) { return m }
            return nil
        }
    }

    /// Signs in to a server that needs it; finishes in the browser.
    func signIn(_ name: String) {
        run(name) {
            let out = await Self.cli(["mcp", "login", name])
            for chat in Chat.running { chat.request(["subtype": "mcp_reconnect", "serverName": name]) }
            _ = await self.probe?.control(["subtype": "mcp_reconnect", "serverName": name])
            return out.status == 0 ? nil : Self.firstLine(out.output) ?? "Sign-in didn't finish."
        }
    }

    /// Adds a server for all folders. `target` is a web address or a command line.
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

    /// Removes a server configured for all folders.
    func remove(_ name: String) {
        run(name) {
            let out = await Self.cli(["mcp", "remove", "--scope", "user", name])
            guard out.status == 0 else { return Self.firstLine(out.output) ?? "Couldn't remove \(name)." }
            self.disabled.remove(name)
            UserDefaults.standard.set(self.disabled.sorted(), forKey: Self.key)
            self.restartProbe()
            return nil
        }
    }

    /// Marks `name` busy, runs `action`, records any error, then rereads the list.
    private func run(_ name: String, _ action: @escaping () async -> String?) {
        working.insert(name)
        Task {
            let error = await action()
            working.remove(name)
            await refresh()
            if let error { problem = error }
        }
    }

    /// A new process picks up configuration changes.
    private func restartProbe() {
        probe?.stop()
        probe = nil
    }

    private static func firstLine(_ s: String) -> String? {
        s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    /// Runs `claude <args>` and returns its combined output and exit status.
    private static func cli(_ args: [String]) async -> (output: String, status: Int32) {
        await withCheckedContinuation { cont in
            let p = AgentCLI.process(AgentCLI.quote(args))
            p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            p.standardInput = FileHandle.nullDevice
            let out = DataBox()
            pipe.fileHandleForReading.readabilityHandler = { h in out.append(h.availableData) }
            p.terminationHandler = { proc in
                pipe.fileHandleForReading.readabilityHandler = nil
                out.append(pipe.fileHandleForReading.readDataToEndOfFile())
                cont.resume(returning: (String(decoding: out.value, as: UTF8.self), proc.terminationStatus))
            }
            do { try p.run() } catch { cont.resume(returning: (error.localizedDescription, -1)) }
        }
    }
}
