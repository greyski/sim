import Foundation

/// The app's own buddy titles by session id, kept separately so the agent's
/// transcripts are never modified.
enum Titles {
    private static let file = "titles.json"

    static func load() -> [String: String] { JSONFile.load(file) ?? [:] }
    static func save(_ m: [String: String]) { JSONFile.save(m, to: file) }

    /// A short title from the opening exchange.
    static func generate(prompt: String, reply: String, on agent: any AgentBackend) async -> String? {
        let input = "User: \(prompt.prefix(1500))\n\nAssistant: \(reply.prefix(1500))"
        let system = "Write a title of 2 to 6 words for this chat, like a buddy name in a messenger. "
            + "Reply with the title only: no quotes, no period."
        guard var t = await agent.ask(system: system, input: input) else { return nil }
        if let firstLine = t.split(separator: "\n").first { t = String(firstLine) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'.“”"))
        return !t.isEmpty && t.count <= 60 ? t : nil
    }
}
