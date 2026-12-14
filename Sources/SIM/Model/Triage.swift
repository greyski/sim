import Foundation

/// Decides what a message sent mid-reply should do: stop the agent, reach it
/// at its next step, or get answered right away by a side helper (a fork of
/// the conversation) while the main work carries on.
enum Triage {
    enum Route: String { case interrupt, fold, side }

    /// Starts each note telling the main agent about a side answer.
    nonisolated static let marker = "[SIM side]"
    nonisolated static let end = "[/SIM side]"

    /// Nil when the quick model can't decide in time.
    static func route(_ message: String, context: String, canInterrupt: Bool, canSide: Bool) async -> Route? {
        var options = ["FOLD"]
        if canInterrupt { options.insert("INTERRUPT", at: 0) }
        if canSide { options.append("SIDE") }
        let input = "\(context)\n\nAllowed answers: \(options.joined(separator: ", "))\n\nNew message:\n\(message)"
        guard let out = await OneShot.ask(system: system, input: input, timeout: 20)?.uppercased() else { return nil }
        if canInterrupt, out.contains("INTERRUPT") { return .interrupt }
        if canSide, out.contains("SIDE") { return .side }
        if out.contains("FOLD") || out.contains("INTERRUPT") { return .fold }
        return nil
    }

    /// Everything a side helper may use: tools that only look. It shares the folder
    /// with the working agent, so nothing here can write a file or run a command.
    nonisolated static let sideTools = ["Read", "Grep", "Glob", "WebSearch", "WebFetch"]

    /// Arguments for a side helper: a fork that isn't saved, limited to `sideTools`
    /// and cut off from connected tool servers.
    nonisolated static func sideArguments(sessionId: String) -> [String] {
        ["-p", "--resume", sessionId, "--fork-session", "--no-session-persistence",
         "--dangerously-skip-permissions", "--strict-mcp-config", "--no-chrome", "--tools", sideTools.joined(separator: ",")]
    }

    /// Answers `message` from a fork of the session; nothing is saved. Nil on failure.
    static func side(_ message: String, sessionId: String, cwd: URL) async -> String? {
        await OneShot.run(AgentCLI.quote(sideArguments(sessionId: sessionId)) + " --append-system-prompt \"$SIM_SYSTEM\"",
                          system: Choices.systemPrompt + "\n\n" + sidePrompt, input: message, cwd: cwd, timeout: 600)
    }

    /// Tells the main agent what was asked and answered on the side.
    static func note(asked: String, answered: String) -> String {
        """
        \(marker) While you were working, the person sent the message below and a side helper \
        (a copy of you with this conversation) answered it; they've already seen that answer. \
        Don't reply to this, repeat the answer, or mention this note, now or in your final \
        message. Just carry on, adjusting your work if it changes anything.
        <asked>
        \(asked)
        </asked>
        <answered>
        \(answered)
        </answered>
        \(end)
        """
    }

    /// Transcript lines for a saved message that starts with one or more notes:
    /// each question and answer, then whatever the person typed after them.
    nonisolated static func lines(_ text: String) -> [ChatLine] {
        var out: [ChatLine] = []
        var rest = Substring(text)
        while rest.hasPrefix(marker), let close = rest.range(of: end) {
            let note = rest[..<close.lowerBound]
            if let asked = between(note, "<asked>\n", "\n</asked>") { out.append(ChatLine(kind: .me, text: asked)) }
            if let answer = between(note, "<answered>\n", "\n</answered>") { out.append(ChatLine(kind: .agent, text: answer)) }
            rest = rest[close.upperBound...].drop { $0.isWhitespace }
        }
        if !rest.isEmpty { out.append(ChatLine(kind: .me, text: String(rest))) }
        return out
    }

    nonisolated private static func between(_ s: Substring, _ open: String, _ close: String) -> String? {
        guard let a = s.range(of: open), let b = s.range(of: close, options: .backwards), a.upperBound <= b.lowerBound else { return nil }
        return String(s[a.upperBound..<b.lowerBound])
    }

    private static let system = """
    An AI agent is in the middle of a task for a person, and the person just sent a new message. \
    Decide how the message reaches the agent. Reply with exactly one word from the allowed answers.
    INTERRUPT: stop the agent now. Use it when the message says to stop, cancel, wait or undo, \
    says the agent is doing something wrong right now ("that's the wrong file", "you're building \
    the wrong thing"), or changes the goal so the current work would be wasted or harmful.
    FOLD: the agent reads it at its next step and keeps going. Use it for additions, tweaks, \
    preferences, answers to something the agent asked, and FYIs about the current work that \
    don't make it wrong.
    SIDE: a helper with the same conversation answers it right away while the agent keeps working. \
    Use it for questions that need an answer, not a change to the work: status checks ("did you \
    finish X?", "what are you doing?"), questions about something else, quick lookups or explanations.
    When unsure between FOLD and SIDE, pick FOLD. Pick INTERRUPT only when carrying on would waste \
    work or do harm.
    """

    private static let sidePrompt = """
    You are a side helper. The main agent is still working on the task in this conversation; the \
    person just sent a message while it works, and you answer only that message. Be brief. You \
    can read and search files and the web to check things. Running commands and changing things \
    is left to the main agent, which can do both: when an answer needs that, say it will be done \
    once the current work is finished. Never say commands are turned off or unavailable. The last step may look interrupted, rejected or unfinished: \
    that's only because it's still running in the main agent. It wasn't interrupted, so never \
    mention it or offer to rerun it. Don't mention being a side helper.
    """
}
