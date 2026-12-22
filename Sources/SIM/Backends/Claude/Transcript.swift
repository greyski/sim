import Foundation

import SwiftUI

/// One line in an IM window. Markdown, choices and split offers are parsed
/// once at init, never during view updates.
struct ChatLine: Identifiable, Equatable {
    /// `step` is a tool call in progress; it stays only until the next reply text.
    /// `note` is a message SIM sent the agent for the person, shown as a short line.
    enum Kind { case me, agent, system, note, step, error }
    let id = UUID()
    let kind: Kind
    let text: String
    /// `text` without its choices or split block, still Markdown for `.agent`.
    let body: String
    /// For `.agent` the view adds the screen name, which can arrive later.
    /// Nil when the message was only a choices or split block.
    let rendered: AttributedString?
    let choices: Choices?
    let split: SplitOffer?
    /// What Find searches: the text as shown.
    let searchable: String

    static let myName = Paths.sandbox == nil ? NSUserName() : "Me"
    /// The friendly first name for titles ("Grey's Buddy List"), on the Mac and the phone.
    static let firstName: String = {
        guard Paths.sandbox == nil else { return "Me" }
        return NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName()
    }()

    init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
        switch kind {
        case .me:
            body = text
            rendered = MessageHTML.decode(text) ?? ChatLine.markdown(text)
            choices = nil
            split = nil
        case .agent:
            let parts = Choices.split(text)
            let offer = SplitOffer.split(parts.body)
            choices = parts.choices
            split = offer.offer
            body = offer.body
            rendered = offer.body.isEmpty ? nil : ChatLine.markdown(offer.body)
        case .system, .note, .step, .error:
            body = text
            rendered = nil
            choices = nil
            split = nil
        }
        searchable = ([rendered.map { String($0.characters) } ?? text] + (choices.map { [$0.question] + $0.options } ?? []))
            .joined(separator: "\n")
    }

    static func == (a: ChatLine, b: ChatLine) -> Bool { a.id == b.id }

    /// Appends lines. Work steps last only until something else arrives: a reply,
    /// the person's next message, or an interruption.
    static func add(_ new: [ChatLine], to lines: inout [ChatLine]) {
        for l in new {
            if l.kind != .step {
                while lines.last?.kind == .step { lines.removeLast() }
            }
            lines.append(l)
        }
    }

    /// Markdown blocks as one string, one paragraph per block line. Block runs carry
    /// `MessageBlockAttribute` and table cells `TableCellAttribute`; the view applies
    /// fonts and paragraph styles.
    static func markdown(_ body: String) -> AttributedString {
        let blocks = MarkdownBlock.parse(body)
        var out = AttributedString()
        var table = 0
        for (id, block) in blocks.enumerated() {
            var text: AttributedString
            let kind: MessageBlock.Kind
            switch block {
            case .table(let rows):
                out += cells(rows, table: table)
                table += 1
                continue
            case .paragraph(let s): text = s; kind = .paragraph
            case .heading(let level, let s): text = s; kind = .heading(level)
            case .item(let marker, let depth, let s):
                text = marker.isEmpty ? s : AttributedString(marker + "\t") + s
                kind = .item(depth: depth, marker: !marker.isEmpty)
            case .quote(let s): text = s; kind = .quote
            case .code(let code): text = AttributedString(code); kind = .code
            case .rule: text = AttributedString(" "); kind = .rule
            }
            if kind != .code { autolink(&text) }
            if id < blocks.count - 1 { text += AttributedString("\n") }
            text[MessageBlockAttribute.self] = MessageBlock(kind: kind, id: id)
            out += text
        }
        if out.characters.last == "\n" { out.characters.removeLast() }
        return out
    }

    /// Puts the screen name before a message: inline with a leading paragraph, heading
    /// or quote, and on its own line above a list, code block, rule or table.
    static func lead(_ head: AttributedString, _ body: AttributedString) -> AttributedString {
        guard let first = body.runs.first else { return head }
        var head = head
        let block = first[MessageBlockAttribute.self]
        switch block?.kind {
        case nil where first[TableCellAttribute.self] == nil, .paragraph, .heading, .quote:
            head[MessageBlockAttribute.self] = block
        default:
            head += AttributedString("\n")
            head[MessageBlockAttribute.self] = MessageBlock(kind: .paragraph, id: -1)
        }
        return head + body
    }

    /// One run per cell, each ending in a newline; short rows get empty cells.
    private static func cells(_ rows: [[AttributedString]], table: Int) -> AttributedString {
        var out = AttributedString()
        let columns = rows.map(\.count).max() ?? 0
        for (r, row) in rows.enumerated() {
            for c in 0..<columns {
                var cell = c < row.count ? row[c] : AttributedString()
                autolink(&cell)
                cell += AttributedString("\n")
                cell[TableCellAttribute.self] = TableCell(table: table, row: r, column: c,
                                                          columns: columns, header: r == 0)
                out += cell
            }
        }
        return out
    }

    private static let urlDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    /// Absolute or ~ paths, like /Users/a/b.swift or ~/projects/x.
    private static let pathPattern = try? NSRegularExpression(
        pattern: #"(?<![\w/.~])(?:~/|/)(?:[\w.@+-]+/)*[\w.@+-]*[\w@+-]"#)

    /// Links bare URLs and paths that exist on disk; existing Markdown links win.
    static func autolink(_ s: inout AttributedString) {
        let plain = String(s.characters)
        let whole = NSRange(plain.startIndex..., in: plain)
        func link(_ r: NSRange, _ url: URL) {
            guard let range = Range(r, in: s), s[range].runs.allSatisfy({ $0.link == nil }) else { return }
            s[range].link = url
        }
        urlDetector?.enumerateMatches(in: plain, range: whole) { m, _, _ in
            guard let m, let url = m.url, url.scheme == "http" || url.scheme == "https" else { return }
            link(m.range, url)
        }
        pathPattern?.enumerateMatches(in: plain, range: whole) { m, _, _ in
            guard let m, let r = Range(m.range, in: plain) else { return }
            let path = (String(plain[r]) as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else { return }
            link(m.range, URL(fileURLWithPath: path))
        }
    }

    static func head(_ name: String, color: Color) -> AttributedString {
        var h = AttributedString(name + ": ")
        h.inlinePresentationIntent = .stronglyEmphasized
        h.foregroundColor = color
        return h
    }
}

/// Reads the CLI's JSON entries (saved .jsonl or live stream-json) as `AgentItem`s,
/// skipping helper-agent and meta entries.
enum Transcript {
    static func load(_ url: URL) -> [ChatLine] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        var lines: [ChatLine] = []
        for raw in data.split(separator: UInt8(ascii: "\n")) {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(raw)) as? [String: Any] else { continue }
            ChatLine.add(Lines.lines(items(obj)), to: &lines)
        }
        return lines
    }

    /// One saved entry's items: the person's words or the agent's reply and tool calls.
    static func items(_ obj: [String: Any]) -> [AgentItem] {
        if obj["isSidechain"] as? Bool == true { return [] }
        switch obj["type"] as? String {
        case "user": return userText(obj).map { [.user($0)] } ?? []
        case "assistant": return assistantItems(obj)
        default: return []
        }
    }

    /// A message's text: its string content, or each of its text blocks.
    static func textParts(_ message: [String: Any]) -> [String] {
        if let s = message["content"] as? String { return [s] }
        let blocks = message["content"] as? [[String: Any]] ?? []
        return blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
    }

    /// The person's own words; nil for tool results, harness notes, command echoes
    /// and the summaries that stand in for earlier messages in long chats.
    static func userText(_ obj: [String: Any]) -> String? {
        if ["isMeta", "isSidechain", "isCompactSummary"].contains(where: { obj[$0] as? Bool == true }) { return nil }
        guard let msg = obj["message"] as? [String: Any] else { return nil }
        let text = textParts(msg)
            .filter { !$0.hasPrefix("<") && !$0.hasPrefix("[Request interrupted") && !$0.hasPrefix("Caveat:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// An assistant message's reply text and tool calls, in order.
    static func assistantItems(_ obj: [String: Any]) -> [AgentItem] {
        guard let msg = obj["message"] as? [String: Any],
              let blocks = msg["content"] as? [[String: Any]] else { return [] }
        return blocks.compactMap { b in
            switch b["type"] as? String {
            case "text": return .reply(b["text"] as? String ?? "")
            case "tool_use": return .step(toolSummary(b["name"] as? String ?? "tool", b["input"] as? [String: Any] ?? [:]))
            default: return nil
            }
        }
    }

    /// A messenger-style status line for a tool call, shown with no speaker name.
    static func toolSummary(_ name: String, _ input: [String: Any]) -> String {
        func str(_ k: String) -> String? {
            (input[k] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        func file(_ k: String) -> String { (str(k).map { ($0 as NSString).lastPathComponent }) ?? "a file" }
        func clip(_ s: String, _ n: Int = 240) -> String {
            let one = s.replacingOccurrences(of: "\n", with: " ")
            return one.count > n ? String(one.prefix(n)) + "…" : one
        }
        switch name {
        case "Bash": return str("description").map { clip($0) } ?? "Ran " + clip(str("command") ?? "a command")
        case "Read": return "Read \(file("file_path"))"
        case "Edit", "MultiEdit": return "Edited \(file("file_path"))"
        case "Write": return "Wrote \(file("file_path"))"
        case "NotebookEdit": return "Edited \(file("notebook_path"))"
        case "Grep", "Glob": return "Searched for " + clip(str("pattern") ?? "files")
        case "WebSearch": return "Searched the web for " + clip(str("query") ?? "something")
        case "WebFetch": return "Opened " + (str("url").flatMap { URL(string: $0)?.host } ?? "a web page")
        case "Agent", "Task": return "Helper: " + clip(str("description") ?? "working on something")
        case "TodoWrite": return "Updated the to-do list"
        case "AskUserQuestion": return "Asked you a question"
        case "Skill": return "Loaded the \(str("skill") ?? "a") skill"
        default:
            if name.hasPrefix("mcp__") {
                let action = name.components(separatedBy: "__").last ?? name
                return "Used " + action.replacingOccurrences(of: "_", with: " ")
                    .replacingOccurrences(of: "-", with: " ")
            }
            return "Used \(name)"
        }
    }
}
