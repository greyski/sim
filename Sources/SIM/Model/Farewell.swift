import Foundation

/// Delete with Summary: saves what a chat learned to its agent's memory
/// before the chat is trashed.
enum Farewell {
    /// Returns an error message, or nil. Callers delete only on nil.
    static func save(_ b: Buddy) async -> String? {
        guard let memory = Backends.get(b.backend).memory else { return nil }
        let today = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        switch await summarize(b, system: system + "\n" + memory.format, preamble: "Today: \(today)\n") {
        case .empty: return "There's nothing in \"\(b.title)\" to summarize."
        case .failed: return "Couldn't summarize \"\(b.title)\", so it wasn't deleted."
        case .done(let reply):
            return memory.save(reply, title: b.title, for: b)
        }
    }

    enum Summary { case empty, failed, done(String) }

    /// Sends the chat's transcript to the model with `system`, after `preamble`.
    static func summarize(_ b: Buddy, system: String, preamble: String = "") async -> Summary {
        let text = transcriptText(await Chat.read(b))
        guard !text.isEmpty else { return .empty }
        guard let reply = await Backends.get(b.backend).ask(system: system,
                                          input: "\(preamble)Chat title: \(b.title)\n\nTranscript:\n\(text)", model: .strong)
        else { return .failed }
        return .done(reply)
    }

    /// Plain text; long transcripts keep only the start and the end.
    nonisolated static func transcriptText(_ chat: [ChatLine]) -> String {
        let lines = chat.compactMap { l -> String? in
            switch l.kind {
            case .me: return "Person: " + MessageHTML.plain(l.text)
            case .agent: return "Assistant: " + l.text
            case .system, .note, .step: return "(" + l.text + ")"
            case .error: return nil
            }
        }
        let all = lines.joined(separator: "\n")
        let head = 20_000, tail = 100_000
        guard all.count > head + tail else { return all }
        return String(all.prefix(head)) + "\n\n[… middle of the chat left out …]\n\n" + String(all.suffix(tail))
    }

    private static let system = """
    A chat with an AI assistant is about to be deleted. Write ONE memory note that keeps what future chats \
    should still know from it: the goal, what was built or decided and why, where things live \
    (paths, repos, URLs), the person's stated preferences and corrections, and anything left \
    unfinished. Skip chit-chat, step-by-step debugging and anything obvious from the files \
    themselves. Convert relative dates to absolute ones. Be concise: about 5 to 20 short lines.
    """
}
