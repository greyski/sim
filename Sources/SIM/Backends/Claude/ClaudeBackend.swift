import Foundation
import SIMCore

/// The Claude CLI: stream-json chats, transcripts under its projects folder,
/// and helpers through print mode.
struct ClaudeBackend: AgentBackend {
    static let command = "claude"
    /// SIM's system prompt plus what's specific to this CLI's tools.
    static let systemPrompt = Choices.systemPrompt + "\n\n" + """
    The AskUserQuestion tool is not available here, even if other instructions say to use it; \
    use a choices block instead. When an interrupt cuts off a tool call, the tool result may say \
    the call was rejected and to stop and wait: in SIM that only means a message arrived. Check \
    what the interrupted command already did, since it may have partly run, then carry on. \
    Each chat's session is named after its screen name. When the person mentions another buddy \
    by screen name, that's the session name to use with ListAgents and SendMessage. Only chats \
    open in SIM are running; if a buddy isn't listed, ask the person to open it from the Buddy \
    List. Background helpers you started keep running through that; stop one (TaskStop) only \
    when the person asks you to cancel it. When the person asks for several related but \
    separable tasks at once, split them across subagents (the Agent tool) running in parallel, \
    each with a clear, self-contained brief and its own files where possible, then review and \
    combine their results yourself. Do small or tightly coupled pieces directly.
    """
    /// The CLI's data: transcripts in `projects/`, live sessions in `sessions/`, settings.
    nonisolated static let home = Paths.home(".claude")
    /// The CLI's registry of live sessions, one JSON file per process.
    nonisolated static var sessions: URL { home.appendingPathComponent("sessions") }
    let cliFolders = [FileManager.default.homeDirectoryForCurrentUser.path + "/.claude/local"]
    let scrubbedEnvPrefixes = ["CLAUDE_CODE", "CLAUDECODE"]
    let models = ClaudeModels.all
    func modelLabel(id: String) -> String { ClaudeModels.label(id: id) }
    let remoteControlSetup: String? = "\(command) remote-control"

    /// The list exists only inside the CLI binary, so it's scraped from there.
    func spinnerVerbs() -> [String]? {
        let candidates = AgentCLI.installFolders.map { $0 + "/" + Self.command }
        guard let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path).resolvingSymlinksInPath(),
                                   options: .alwaysMapped),
              let start = data.range(of: Data("[\"Accomplishing\",".utf8)),
              let end = data.range(of: Data("]".utf8), in: start.upperBound..<min(data.count, start.upperBound + 20_000))
        else { return nil }
        let chunk = String(decoding: data[(start.lowerBound + 1)..<end.lowerBound], as: UTF8.self)
        let list = chunk.split(separator: ",").compactMap { part -> String? in
            let w = part.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            // Escaped (non-ASCII) words would display garbled.
            guard !w.isEmpty, !w.contains("\\"), w.count < 30 else { return nil }
            return w
        }
        return list.count >= 20 ? list : nil
    }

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
