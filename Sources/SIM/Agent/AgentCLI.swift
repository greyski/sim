import Foundation

/// Runs the agent CLI through a login shell. The usual install folders are
/// appended to PATH because Dock-launched apps get launchd's bare PATH and
/// `zsh -l` skips ~/.zshrc.
enum AgentCLI {
    nonisolated static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        // Inherited agent session markers disable transcript saving.
        for k in env.keys where k.hasPrefix("CLAUDE_CODE") || k == "CLAUDECODE" { env[k] = nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = [home + "/.local/bin", home + "/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        return env
    }

    /// `quotedArgs` must already be shell-quoted (see `quote`).
    nonisolated static func process(_ quotedArgs: String) -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "exec claude \(quotedArgs)"]
        p.environment = environment
        return p
    }

    nonisolated static func quote(_ args: [String]) -> String {
        args.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
    }
}
