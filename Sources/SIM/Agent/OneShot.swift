import Foundation

/// A single tool-less, unsaved prompt to the agent CLI. The system prompt
/// goes through the environment to avoid shell quoting.
enum OneShot {
    static func ask(system: String, model: String = "haiku", input: String, timeout: TimeInterval = 300) async -> String? {
        await run("-p --model \(AgentCLI.quote([model])) --no-session-persistence --no-chrome --tools '' --system-prompt \"$SIM_SYSTEM\"",
                  system: system, input: input, cwd: FileManager.default.temporaryDirectory, timeout: timeout)
    }

    /// Runs the CLI with `input` on stdin and `system` in `$SIM_SYSTEM`.
    /// The trimmed reply, or nil on failure or in the sandbox.
    static func run(_ quotedArgs: String, system: String, input: String, cwd: URL, timeout: TimeInterval) async -> String? {
        if Paths.sandbox != nil { return nil }
        let r = await AgentCLI.run(quotedArgs, input: Data(input.utf8), cwd: cwd,
                                   extraEnv: ["SIM_SYSTEM": system], timeout: timeout)
        let text = String(decoding: r.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return r.status == 0 && !text.isEmpty ? text : nil
    }
}
