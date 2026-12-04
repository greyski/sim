import Foundation
import os

/// One saved agent conversation, shown as a buddy in the Buddy List.
/// A value snapshot of a transcript's header; `title` is the only mutable
/// field, overlaid with the app's own rename when there is one.
struct Buddy: Identifiable, Hashable {
    /// The session id.
    let id: String
    /// The transcript .jsonl file.
    let path: URL
    /// Shown title: the app's rename if any, else `baseTitle`.
    var title: String
    /// The agent's own title, or the first prompt.
    let baseTitle: String
    let cwd: String?
    let modified: Date
    /// Tooltip lines after the title ("Last active …", "In ~/…"), formatted
    /// once at creation.
    let info: String

    init(id: String, path: URL, title: String, cwd: String?, modified: Date) {
        self.id = id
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

/// Builds the buddy list from the agent CLI's transcripts in
/// ~/.claude/projects/<dir>/<session>.jsonl. Only headers are read (title,
/// first prompt, working folder), using a byte search to skip lines before
/// any JSON decoding. Results are cached by modification date behind a lock,
/// so repeated scans re-read only changed files and are safe off the main
/// thread.
enum SessionIndex {
    static var projectsDir: URL {
        Paths.agentHome.appendingPathComponent("projects", isDirectory: true)
    }

    private static let cache = OSAllocatedUnfairLock<[URL: (Date, Buddy?)]>(initialState: [:])

    /// Every session with a real user message, most recent first.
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

    /// Title (custom > AI title > first prompt) and working folder. Nil if the
    /// file has no real user message (empty or helper-only sessions). A
    /// custom title equal to the session's name is that name (SIM names
    /// sessions after their screen names), not a title, so it's skipped.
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
