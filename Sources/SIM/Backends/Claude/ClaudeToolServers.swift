import Foundation

/// Tool server setup through `claude mcp`, at user scope so every folder sees it.
struct ClaudeToolServers: ToolServerConfig {
    let browserServer: String? = "claude-in-chrome"

    func add(name: String, target: String) async -> String? {
        var args = ["mcp", "add", "--scope", "user"]
        if target.hasPrefix("http://") || target.hasPrefix("https://") {
            args += ["--transport", "http", name, target]
        } else {
            args += [name, "--"] + target.split(separator: " ").map(String.init)
        }
        let out = await Self.cli(args)
        return out.status == 0 ? nil : Self.firstLine(out.output) ?? "Couldn't add \(name)."
    }

    func remove(_ name: String) async -> String? {
        let out = await Self.cli(["mcp", "remove", "--scope", "user", name])
        return out.status == 0 ? nil : Self.firstLine(out.output) ?? "Couldn't remove \(name)."
    }

    /// The CLI only waits for the browser in a terminal, so this runs in a pseudo-terminal.
    /// Its own browser launch is turned off (`BROWSER`); the page it prints goes to `open`.
    func signIn(_ name: String, open: @escaping @Sendable (URL) -> Void) async -> String? {
        let args = ["-q", "/dev/null", ClaudeBackend.command, "mcp", "login", name]
        let page = PageFinder(open: open)
        let r = await AgentCLI.run("/usr/bin/script", AgentCLI.quote(args), mergeStderr: true,
                                   cwd: FileManager.default.homeDirectoryForCurrentUser,
                                   extraEnv: ["BROWSER": "/usr/bin/true"], timeout: 300, onOutput: page.read)
        guard r.status != 0, !Task.isCancelled else { return nil }
        let lines = AgentCLI.plainLines(String(decoding: r.output, as: UTF8.self))
        return lines.first { $0.hasPrefix("Couldn't") || $0.localizedCaseInsensitiveContains("error") }
            ?? "Sign-in didn't finish. Try again, and finish in the browser within 5 minutes."
    }

    private static func firstLine(_ s: String) -> String? {
        AgentCLI.plainLines(s).first
    }

    /// Output is stdout and stderr combined.
    private static func cli(_ args: [String]) async -> (output: String, status: Int32) {
        let r = await AgentCLI.run(ClaudeBackend.command, AgentCLI.quote(args), mergeStderr: true,
                                   cwd: FileManager.default.homeDirectoryForCurrentUser, timeout: 120)
        return (String(decoding: r.output, as: UTF8.self), r.status)
    }
}

/// Watches terminal output for the first web address on a finished line.
final class PageFinder: @unchecked Sendable {
    private let open: @Sendable (URL) -> Void
    private let lock = NSLock()
    private var text = ""
    private var found = false

    init(open: @escaping @Sendable (URL) -> Void) { self.open = open }

    func read(_ chunk: Data) {
        let url: URL? = lock.withLock {
            guard !found else { return nil }
            text += String(decoding: chunk, as: UTF8.self)
            guard let end = text.lastIndex(where: \.isNewline) else { return nil }
            let page = AgentCLI.plainLines(String(text[..<end])).lazy
                .compactMap { $0.split(separator: " ").first { $0.hasPrefix("https://") } }
                .first.flatMap { URL(string: String($0)) }
            found = page != nil
            return page
        }
        if let url { open(url) }
    }
}
