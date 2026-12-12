import Foundation

/// Merge Chats: folds several chats on one topic into the buddy you keep.
///
/// Each of the other chats is summarized into a briefing; the briefings go to
/// the kept buddy as one catch-up message in its own conversation, so it
/// carries their context from then on. Once the kept buddy has answered, the
/// others move to the Trash (recoverable). Nothing is trashed if a summary
/// fails. The catch-up message starts with `marker`, so the transcript shows
/// it as a short "merged N chats" line instead of the whole text.
/// Main-actor only; one merge at a time.
@MainActor
@Observable
final class Merger {
    static let shared = Merger()

    /// What the running merge is doing ("Summarizing 2 of 4…"), nil when idle.
    private(set) var step: String?

    /// First line of every catch-up message.
    nonisolated static let marker = "[SIM merge]"

    /// Merges `others` into `keep`. Returns a problem to show, or nil.
    func merge(keep: Buddy, others: [Buddy]) async -> String? {
        guard step == nil else { return "A merge is already running." }
        guard !others.isEmpty else { return nil }
        let state = AppState.shared
        if let busy = ([keep] + others).first(where: { state.runningElsewhere($0.id) }) {
            return "\"\(busy.title)\" is running in another window (like a terminal). Quit it there first."
        }
        defer { step = nil }

        var briefs: [(title: String, date: Date, text: String)] = []
        for (i, b) in others.enumerated() {
            step = "Summarizing \(i + 1) of \(others.count)…"
            let text = await Task.detached(priority: .userInitiated) { Farewell.transcriptText(b.path) }.value
            if text.isEmpty { continue }
            guard let brief = await OneShot.ask(system: Merger.system, model: "sonnet",
                                                input: "Chat title: \(b.title)\n\nTranscript:\n\(text)") else {
                return "Couldn't summarize \"\(b.title)\", so nothing was merged."
            }
            briefs.append((b.title, b.modified, brief.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        let name = ScreenNames.name(for: keep.id) ?? keep.title
        if !briefs.isEmpty {
            step = "Catching up \(name)…"
            IMWindows.show(IMRef(key: keep.id))
            guard let chat = Chat.live(keep.id) else { return "Couldn't open \(name)'s chat, so nothing was merged." }
            guard await Merger.wait(seconds: 30, until: { chat.ready }) else {
                return "\(name)'s chat didn't finish loading, so nothing was merged."
            }
            chat.send(Merger.catchUp(briefs), display: Merger.shown(count: briefs.count, titles: briefs.map(\.title)))
            // Trash the others only once the kept buddy has the briefings.
            _ = await Merger.wait(seconds: 300, until: { !chat.busy })
        }

        step = "Moving the old chats to the Trash…"
        let problems = others.compactMap { state.delete($0, permanently: false) }
        return problems.isEmpty ? nil : problems.joined(separator: "\n")
    }

    /// Polls `condition` every half second; false if it's still false after `seconds`.
    private static func wait(seconds: Double, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end { return false }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return true
    }

    /// The catch-up message sent to the kept buddy.
    nonisolated static func catchUp(_ briefs: [(title: String, date: Date, text: String)]) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        var s = "\(marker) \(briefs.count == 1 ? "An older chat" : "\(briefs.count) older chats") on this topic "
            + "\(briefs.count == 1 ? "was" : "were") merged into this one and moved to the Trash. "
            + "Their briefings are below; treat them as part of this conversation from now on. "
            + "Reply in one or two sentences: what's new to you, and anything that conflicts with this chat.\n"
        for b in briefs {
            s += "\n## \"\(b.title)\" (last active \(f.string(from: b.date)))\n\(b.text)\n"
        }
        return s
    }

    /// The short transcript line standing in for a catch-up message.
    nonisolated static func shown(count: Int, titles: [String]) -> String {
        "merged \(count) chat\(count == 1 ? "" : "s") into this one: " + titles.joined(separator: ", ")
    }

    /// The short line for a saved catch-up message, read back from its text.
    nonisolated static func shown(_ text: String) -> String {
        let titles = text.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("## \""), let end = line.range(of: "\" (last active") else { return nil }
            return String(line[line.index(line.startIndex, offsetBy: 4)..<end.lowerBound])
        }
        return shown(count: titles.count, titles: titles)
    }

    private static let system = """
    You brief an assistant that will carry on the same topic in a different chat, so it never needs the \
    old chat. From the transcript, write compact Markdown bullets under these bold labels, skipping any \
    that are empty: **Goal** (what the person wanted), **Decided** (decisions and why), **Facts** (numbers, \
    prices, dates, names, contacts, places, accounts), **Made** (files, paths, links, commands, drafts), \
    **Open** (unfinished items and next steps). Use absolute dates. No pleasantries, no narration of the \
    chat itself. Under 300 words.
    """
}
