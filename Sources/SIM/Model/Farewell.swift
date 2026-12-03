import Foundation

/// Delete with Summary: before a chat is trashed, distills what it learned
/// and decided into a memory file in the chat's project memory folder, so
/// future chats in that project keep the knowledge.
///
/// The model replies with the whole file (frontmatter plus bullet body). The
/// file is named from its `name` slug, suffixed to avoid collisions, and a
/// pointer line is appended to `MEMORY.md`. Every failure returns a
/// user-facing message; callers delete the chat only on success (nil).
enum Farewell {
    /// Writes the memory file. Returns an error message, or nil on success.
    static func save(_ b: Buddy) async -> String? {
        let text = await Task.detached(priority: .userInitiated) { transcriptText(b.path) }.value
        guard !text.isEmpty else { return "There's nothing in \"\(b.title)\" to summarize." }
        let today = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        guard let reply = await OneShot.ask(system: system, model: "sonnet",
                                          input: "Today: \(today)\nChat title: \(b.title)\n\nTranscript:\n\(text)")
        else { return "Couldn't summarize \"\(b.title)\", so it wasn't deleted." }
        return write(reply, title: b.title, dir: b.path.deletingLastPathComponent().appendingPathComponent("memory"))
    }

    /// The conversation as plain lines; long transcripts keep only the start
    /// and the end.
    nonisolated static func transcriptText(_ url: URL) -> String {
        let lines = Transcript.load(url).compactMap { l -> String? in
            switch l.kind {
            case .me: return "Person: " + MessageHTML.plain(l.text)
            case .agent: return "Assistant: " + l.text
            case .system: return "(" + l.text + ")"
            case .error: return nil
            }
        }
        let all = lines.joined(separator: "\n")
        let head = 20_000, tail = 100_000
        guard all.count > head + tail else { return all }
        return String(all.prefix(head)) + "\n\n[… middle of the chat left out …]\n\n" + String(all.suffix(tail))
    }

    /// Validates the reply, writes the memory file, and updates the index.
    private static func write(_ reply: String, title: String, dir: URL) -> String? {
        var file = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if file.hasPrefix("```") {
            file = file.split(separator: "\n").dropFirst().filter { !$0.hasPrefix("```") }.joined(separator: "\n")
        }
        func field(_ k: String) -> String? {
            file.split(separator: "\n").first { $0.hasPrefix(k + ":") }
                .map { $0.dropFirst(k.count + 1).trimmingCharacters(in: .whitespaces) }
        }
        guard file.hasPrefix("---"), let rawName = field("name"), let desc = field("description") else {
            return "The summary of \"\(title)\" came back malformed, so it wasn't deleted."
        }
        let slug = rawName.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
            .reduce(into: "") { s, c in if !(c == "-" && s.last == "-") { s.append(c) } }
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var name = slug.isEmpty ? "deleted-chat" : slug, n = 2
            while fm.fileExists(atPath: dir.appendingPathComponent(name + ".md").path) { name = "\(slug)-\(n)"; n += 1 }
            try (file + "\n").write(to: dir.appendingPathComponent(name + ".md"), atomically: true, encoding: .utf8)
            let index = dir.appendingPathComponent("MEMORY.md")
            var idx = (try? String(contentsOf: index, encoding: .utf8)) ?? "# Memory Index\n"
            if !idx.hasSuffix("\n") { idx += "\n" }
            idx += "- [\(title)](\(name).md) — \(desc)\n"
            try idx.write(to: index, atomically: true, encoding: .utf8)
            Log.info("farewell memory \(dir.appendingPathComponent(name + ".md").path)")
            return nil
        } catch {
            return "Couldn't save the summary of \"\(title)\" (\(error.localizedDescription)), so it wasn't deleted."
        }
    }

    private static let system = """
    A chat with an AI assistant is about to be deleted. Write ONE memory file that keeps what future chats \
    should still know from it: the goal, what was built or decided and why, where things live \
    (paths, repos, URLs), the person's stated preferences and corrections, and anything left \
    unfinished. Skip chit-chat, step-by-step debugging and anything obvious from the files \
    themselves. Convert relative dates to absolute ones. Be concise: about 5 to 20 short lines.
    Reply with the file only, exactly in this form:
    ---
    name: <short-kebab-case-slug>
    description: <one-line summary used to decide relevance later>
    metadata:
      type: project
    ---

    <the facts, as short bullet lines>
    """
}
