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

    /// The CLI's registry of live sessions, one JSON file per process.
    nonisolated static var sessions: URL { agentHome.appendingPathComponent("sessions") }

    /// App preferences. A sandbox keeps its own throwaway file inside the sandbox folder,
    /// so tests never read or change real settings. `UserDefaults` is thread-safe.
    nonisolated(unsafe) static let defaults: UserDefaults = sandbox
        .flatMap { UserDefaults(suiteName: $0.appendingPathComponent("Preferences").path) } ?? .standard

    nonisolated static let log: URL = sandbox?.appendingPathComponent("SIM.log")
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SIM.log")
}

/// A small JSON file in `Paths.appSupport`, like `titles.json`.
enum JSONFile {
    /// Nil if the file is missing or doesn't decode.
    static func load<T: Decodable>(_ name: String) -> T? {
        guard let d = try? Data(contentsOf: Paths.appSupport.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    /// `pretty` writes indented output with sorted keys.
    static func save<T: Encodable>(_ value: T, to name: String, pretty: Bool = false) {
        let enc = JSONEncoder()
        if pretty { enc.outputFormatting = [.prettyPrinted, .sortedKeys] }
        if let d = try? enc.encode(value) {
            try? d.write(to: Paths.appSupport.appendingPathComponent(name), options: .atomic)
        }
    }
}
