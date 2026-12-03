import Foundation

/// The app's own buddy titles (renames and generated titles), keyed by
/// session id and stored in ~/Library/Application Support/SIM/titles.json so
/// the agent's transcripts are never modified. Writes are atomic.
enum Titles {
    private static let url = Paths.appSupport.appendingPathComponent("titles.json")

    static func load() -> [String: String] {
        guard let d = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return m
    }

    static func save(_ m: [String: String]) {
        if let d = try? JSONEncoder().encode(m) { try? d.write(to: url, options: .atomic) }
    }

    /// A short title from the opening exchange, made by a quick one-shot call
    /// that saves no session and can't use tools. Nil on any failure.
    static func generate(prompt: String, reply: String) async -> String? {
        let input = "User: \(prompt.prefix(1500))\n\nAssistant: \(reply.prefix(1500))"
        let system = "Write a title of 2 to 6 words for this chat, like a buddy name in a messenger. "
            + "Reply with the title only: no quotes, no period."
        guard var t = await OneShot.ask(system: system, input: input) else { return nil }
        if let firstLine = t.split(separator: "\n").first { t = String(firstLine) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'.“”"))
        return !t.isEmpty && t.count <= 60 ? t : nil
    }
}
