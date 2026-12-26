import Foundation
import os
import SIMCore

/// One saved conversation, shown as a buddy in the Buddy List.
struct Buddy: Identifiable, Hashable {
    /// The session id.
    let id: String
    let path: URL
    /// The app's own title if any, else `baseTitle`.
    var title: String
    /// The agent's own title, or the first prompt.
    let baseTitle: String
    let cwd: String?
    let modified: Date
    /// Tooltip text, formatted once.
    let info: String
    /// The agent the chat runs on; it never changes.
    let backend: BackendID

    init(id: String, path: URL, title: String, cwd: String?, modified: Date, backend: BackendID = .claude) {
        self.id = id
        self.backend = backend
        self.path = path
        self.title = title
        self.baseTitle = title
        self.cwd = cwd
        self.modified = modified
        var t = "Last active \(modified.formatted(date: .abbreviated, time: .shortened))"
        if let cwd { t += "\nIn \(cwd.replacingOccurrences(of: NSHomeDirectory(), with: "~"))" }
        info = t
    }
}

/// Builds the buddy list from the CLI's transcripts. A byte search skips
/// uninteresting lines before any JSON decoding, and results are cached by
/// modification date so rescans read only changed files.
enum SessionIndex {
    static var projectsDir: URL {
        ClaudeBackend.home.appendingPathComponent("projects", isDirectory: true)
    }

    /// Why a scan might find nothing: "missing", "unreadable", "empty" or "ok".
    static func folderState() -> String {
        let fm = FileManager.default
        guard fm.fileExists(atPath: projectsDir.path) else { return "missing" }
        guard let dirs = try? fm.contentsOfDirectory(atPath: projectsDir.path) else { return "unreadable" }
        return dirs.isEmpty ? "empty" : "ok"
    }

    private static let cache = OSAllocatedUnfairLock<[URL: (Date, Buddy?)]>(initialState: [:])

    /// Sessions with a real user message, most recent first.
    static func scan() -> [Buddy] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: projectsDir, includingPropertiesForKeys: nil) else { return [] }
        var out: [Buddy] = []
        for dir in dirs {
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for f in files where f.pathExtension == "jsonl" {
                let mod = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let hit = cache.withLock { $0[f] }
                if let hit, hit.0 == mod {
                    if let b = hit.1 { out.append(b) }
                    continue
                }
                let b = readHeader(f, modified: mod)
                cache.withLock { $0[f] = (mod, b) }
                if let b { out.append(b) }
            }
        }
        return out.sorted { $0.modified > $1.modified }
    }

    private enum Marker {
        static let customTitle = Data("\"custom-title\"".utf8)
        static let aiTitle = Data("\"ai-title\"".utf8)
        static let agentName = Data("\"agent-name\"".utf8)
        static let user = Data("\"type\":\"user\"".utf8)
        static let cwd = Data("\"cwd\"".utf8)
    }

    /// Title is custom, then AI title, then first prompt. A custom title equal
    /// to the agent name is skipped: SIM names sessions after screen names.
    static func readHeader(_ url: URL, modified: Date) -> Buddy? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        var custom: String?, ai: String?, agent: String?, firstPrompt: String?, cwd: String?
        for line in data.split(separator: UInt8(ascii: "\n")) {
            let interesting = line.range(of: Marker.customTitle) != nil
                || line.range(of: Marker.aiTitle) != nil
                || line.range(of: Marker.agentName) != nil
                || (firstPrompt == nil && line.range(of: Marker.user) != nil)
                || (cwd == nil && line.range(of: Marker.cwd) != nil)
            if !interesting { continue }
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            if cwd == nil, let c = obj["cwd"] as? String { cwd = c }
            switch obj["type"] as? String {
            case "custom-title": custom = obj["customTitle"] as? String ?? custom
            case "ai-title": ai = obj["aiTitle"] as? String ?? ai
            case "agent-name": agent = obj["agentName"] as? String ?? agent
            case "user" where firstPrompt == nil:
                if let t = Transcript.userText(obj) { firstPrompt = MessageHTML.plain(t) }
            default: break
            }
        }
        guard let first = firstPrompt else { return nil }
        if custom != nil, custom == agent { custom = nil }
        let title = custom ?? ai ?? String(first.prefix(60))
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return Buddy(id: url.deletingPathExtension().lastPathComponent, path: url,
                     title: clean, cwd: cwd, modified: modified)
    }
}
