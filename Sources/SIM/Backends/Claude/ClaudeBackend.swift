import Foundation
import SIMCore

/// The Claude CLI: stream-json chats, transcripts under its projects folder,
/// and helpers through print mode.
struct ClaudeBackend: AgentBackend {
    static let command = "claude"
    /// The CLI's data: transcripts in `projects/`, live sessions in `sessions/`, settings.
    nonisolated static let home = Paths.home(".claude")
    /// The CLI's registry of live sessions, one JSON file per process.
    nonisolated static var sessions: URL { home.appendingPathComponent("sessions") }
    let cliFolders = [FileManager.default.homeDirectoryForCurrentUser.path + "/.claude/local"]
    let scrubbedEnvPrefixes = ["CLAUDE_CODE", "CLAUDECODE"]

    let id = BackendID.claude
    let name = "Claude"
    let icon = "octopus"
    let capabilities = Set(AgentCapability.allCases)
    let history: any HistoryStore = ClaudeHistory()
    let registry: (any LiveRegistry)? = ClaudeRegistry()

    @MainActor var auth: any AgentAuth { Auth.shared }
    let toolServers: (any ToolServerConfig)? = ClaudeToolServers()

    @MainActor func session(onEvent: @escaping (AgentEvent) -> Void) -> any AgentSession {
        ClaudeLink(onEvent: onEvent)
    }

    func ask(system: String, input: String, model: HelperModel, timeout: TimeInterval) async -> String? {
        let alias = model == .strong ? "sonnet" : "haiku"
        return await Self.run("-p --model \(AgentCLI.quote([alias])) --no-session-persistence --no-chrome --tools '' --system-prompt \"$SIM_SYSTEM\"",
                              system: system, input: input, cwd: FileManager.default.temporaryDirectory, timeout: timeout)
    }

    func side(_ message: String, system: String, sessionId: String, cwd: URL) async -> String? {
        await Self.run(AgentCLI.quote(Self.sideArguments(sessionId: sessionId)) + " --append-system-prompt \"$SIM_SYSTEM\"",
                       system: system, input: message, cwd: cwd, timeout: 600)
    }

    /// The CLI's auto-memory folder for the chat's project.
    func memoryFolder(_ b: Buddy) -> URL {
        b.path.deletingLastPathComponent().appendingPathComponent("memory")
    }

    /// Everything a side helper may use: tools that only look. It shares the folder
    /// with the working agent, so nothing here can write a file or run a command.
    static let sideTools = ["Read", "Grep", "Glob", "WebSearch", "WebFetch"]

    /// Arguments for a side helper: a fork that isn't saved, limited to `sideTools`
    /// and cut off from connected tool servers.
    static func sideArguments(sessionId: String) -> [String] {
        ["-p", "--resume", sessionId, "--fork-session", "--no-session-persistence",
         "--dangerously-skip-permissions", "--strict-mcp-config", "--no-chrome", "--tools", sideTools.joined(separator: ",")]
    }

    /// Runs the CLI with `input` on stdin and `system` in `$SIM_SYSTEM`, which avoids
    /// shell quoting. The trimmed reply, or nil on failure or in the sandbox.
    private static func run(_ quotedArgs: String, system: String, input: String, cwd: URL, timeout: TimeInterval) async -> String? {
        if Paths.sandbox != nil { return nil }
        let r = await AgentCLI.run(command, quotedArgs, input: Data(input.utf8), cwd: cwd,
                                   extraEnv: ["SIM_SYSTEM": system], timeout: timeout)
        let text = String(decoding: r.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return r.status == 0 && !text.isEmpty ? text : nil
    }
}
