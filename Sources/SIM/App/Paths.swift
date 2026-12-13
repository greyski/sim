@_exported import SIMCore
import Foundation

/// File locations. Setting `SIM_SANDBOX` to a folder moves everything inside
/// it and disables one-shot agent calls, so tests never touch real chats.
enum Paths {
    nonisolated static let sandbox: URL? = ProcessInfo.processInfo.environment["SIM_SANDBOX"]
        .map { URL(fileURLWithPath: $0, isDirectory: true) }

    /// Created on first use.
    nonisolated static let appSupport: URL = {
        let base = sandbox?.appendingPathComponent("AppSupport", isDirectory: true)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("SIM", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// The CLI's data: transcripts in `projects/`, live sessions in `sessions/`.
    nonisolated static let agentHome: URL = sandbox?.appendingPathComponent(".claude", isDirectory: true)
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)

    nonisolated static let log: URL = sandbox?.appendingPathComponent("SIM.log")
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SIM.log")
}
