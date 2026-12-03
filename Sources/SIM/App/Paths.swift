import Foundation

/// Where the app reads and writes: its own data in Application Support/SIM,
/// the agent CLI's data in ~/.claude, and the debug log.
///
/// Setting the `SIM_SANDBOX` environment variable to a folder moves all three
/// inside it (`AppSupport/`, `.claude/`, `SIM.log`) and turns off one-shot
/// agent calls, so tests run against fixture files and never touch the
/// person's real chats.
enum Paths {
    nonisolated static let sandbox: URL? = ProcessInfo.processInfo.environment["SIM_SANDBOX"]
        .map { URL(fileURLWithPath: $0, isDirectory: true) }

    /// The app's data folder, created on first use.
    nonisolated static let appSupport: URL = {
        let base = sandbox?.appendingPathComponent("AppSupport", isDirectory: true)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("SIM", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// The agent CLI's data folder (transcripts in `projects/`, live sessions in `sessions/`).
    nonisolated static let agentHome: URL = sandbox?.appendingPathComponent(".claude", isDirectory: true)
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)

    nonisolated static let log: URL = sandbox?.appendingPathComponent("SIM.log")
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SIM.log")
}
