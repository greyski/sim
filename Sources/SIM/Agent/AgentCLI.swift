import Foundation

/// Launches the `claude` CLI through a login shell so it gets the user's
/// PATH, with the usual install folders appended because Dock-launched apps
/// inherit launchd's bare PATH and `zsh -l` skips ~/.zshrc. The shell
/// `exec`s claude, so the process id is claude's own.
enum AgentCLI {
    /// The app's environment, cleaned of agent session markers, with an extended PATH.
    nonisolated static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        // Inherited agent session markers disable transcript saving.
        for k in env.keys where k.hasPrefix("CLAUDE_CODE") || k == "CLAUDECODE" { env[k] = nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = [home + "/.local/bin", home + "/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        return env
    }

    /// A process that runs `claude <args>` (args already shell-quoted).
    nonisolated static func process(_ quotedArgs: String) -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "exec claude \(quotedArgs)"]
        p.environment = environment
        return p
    }

    /// Single-quotes each argument for zsh and joins them with spaces.
    nonisolated static func quote(_ args: [String]) -> String {
        args.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
    }
}
