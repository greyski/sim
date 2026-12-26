import Foundation

/// The CLI's auto-memory: one Markdown file per note, with name and description
/// frontmatter, listed in the folder's `MEMORY.md`.
struct ClaudeMemory: AgentMemory {
    let format = """
    Reply with the file only, exactly in this form:
    ---
    name: <short-kebab-case-slug>
    description: <one-line summary used to decide relevance later>
    metadata:
      type: project
    ---

    <the facts, as short bullet lines>
    """

    /// Writes the reply as a memory file in the project's memory folder and adds it to `MEMORY.md`.
    func save(_ reply: String, title: String, for b: Buddy) -> String? {
        let dir = b.path.deletingLastPathComponent().appendingPathComponent("memory")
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
}
