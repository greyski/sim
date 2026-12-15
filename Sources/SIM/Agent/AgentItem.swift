import Foundation

/// What an agent said or did, in terms any agent's adapter can produce. SIM turns
/// items into transcript lines the same way whichever agent a chat runs.
enum AgentItem: Equatable {
    /// The person's message, as the agent recorded it (a saved chat or a replay).
    case user(String)
    /// Reply text; one item may hold several paragraphs.
    case reply(String)
    /// A one-line description of a tool the agent used, like "Read Chat.swift".
    case step(String)
}

/// Builds transcript lines from agent items: replies split into IM-style messages,
/// tool steps as status lines, and messages SIM wrote shown as their short line.
enum Lines {
    static func lines(_ items: [AgentItem]) -> [ChatLine] { items.flatMap(lines) }

    static func lines(_ item: AgentItem) -> [ChatLine] {
        switch item {
        case .user(let t):
            if let shown = Handoff.shown(t) { return [ChatLine(kind: .note, text: shown)] }
            return t.hasPrefix(Triage.marker) ? Triage.lines(t) : [ChatLine(kind: .me, text: t)]
        case .reply(let t):
            return paragraphs(t.trimmingCharacters(in: .whitespacesAndNewlines)).map { ChatLine(kind: .agent, text: $0) }
        case .step(let t):
            return [ChatLine(kind: .step, text: t)]
        }
    }

    /// Splits a reply into separate messages at blank lines, IM style. Code fences
    /// stay whole, a lead-in ending in ":" stays with what follows, and list items
    /// separated by blank lines stay one list. A formatted reply (see `isFormatted`)
    /// stays one message, so it reads as a whole.
    static func paragraphs(_ text: String) -> [String] {
        if isFormatted(text) { return text.isEmpty ? [] : [text] }
        var out: [[Substring]] = []
        var cur: [Substring] = []
        var fenced = false
        var gap = false
        func isItem(_ l: Substring) -> Bool {
            let t = l.drop { $0 == " " }
            if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("+ ") { return true }
            let digits = t.prefix { $0.isNumber }
            return !digits.isEmpty && (t.dropFirst(digits.count).hasPrefix(". ") || t.dropFirst(digits.count).hasPrefix(") "))
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let blank = line.allSatisfy(\.isWhitespace)
            if !fenced && blank {
                if !cur.isEmpty { gap = true }
                continue
            }
            if gap {
                let last = cur.last { !$0.allSatisfy(\.isWhitespace) } ?? ""
                let keep = last.hasSuffix(":") || (isItem(line) && (isItem(last) || last.first == " "))
                if keep { cur.append("") } else { out.append(cur); cur = [] }
                gap = false
            }
            if line.drop(while: { $0 == " " }).hasPrefix("```") { fenced.toggle() }
            cur.append(line)
        }
        if !cur.isEmpty { out.append(cur) }
        return out.map { $0.joined(separator: "\n") }
    }

    /// True when a reply uses Markdown structure: headings, lists, quotes, tables,
    /// rules or code blocks. Question and new-chat blocks don't count.
    static func isFormatted(_ text: String) -> Bool {
        var fence: Substring?
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.drop { $0 == " " }
            if line.hasPrefix("```") {
                if fence == nil {
                    let info = line.dropFirst(3).prefix { !$0.isWhitespace }
                    fence = info
                    if info != "choices" && info != "split" { return true }
                } else {
                    fence = nil
                }
                continue
            }
            if fence != nil { continue }
            let hashes = line.prefix { $0 == "#" }.count
            if (1...6).contains(hashes) && line.dropFirst(hashes).first == " " { return true }
            if line.hasPrefix("> ") || line == ">" { return true }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") { return true }
            let digits = line.prefix { $0.isNumber }
            if !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(". ") || line.dropFirst(digits.count).hasPrefix(") ") { return true }
            let bare = line.filter { !$0.isWhitespace }
            if bare.count >= 3, let c = bare.first, "-*_".contains(c), bare.allSatisfy({ $0 == c }) { return true }
            if line.hasPrefix("|"), bare.contains("---") { return true }
        }
        return false
    }
}
