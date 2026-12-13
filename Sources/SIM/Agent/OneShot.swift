import Foundation

/// A single tool-less, unsaved prompt to the agent CLI. The system prompt
/// goes through the environment to avoid shell quoting.
enum OneShot {
    static func ask(system: String, model: String = "haiku", input: String, timeout: TimeInterval = 300) async -> String? {
        if Paths.sandbox != nil { return nil }
        let r = await AgentCLI.run("-p --model \(AgentCLI.quote([model])) --no-session-persistence --tools '' --system-prompt \"$SIM_SYSTEM\"",
                                   input: Data(input.utf8), cwd: FileManager.default.temporaryDirectory,
                                   extraEnv: ["SIM_SYSTEM": system], timeout: timeout)
        let text = String(decoding: r.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return r.status == 0 && !text.isEmpty ? text : nil
    }
}
