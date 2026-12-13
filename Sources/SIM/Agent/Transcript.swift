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

    static let myName = Paths.sandbox == nil ? NSUserName() : "Me"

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

    /// Inline Markdown plus pipe tables; the view applies fonts.
    static func markdown(_ body: String) -> AttributedString {
        var out = AttributedString()
        var table = 0
        for block in blocks(body) {
            switch block {
            case .text(let t):
                out += inline(t)
            case .table(let rows):
                let columns = rows.map(\.count).max() ?? 0
                for (r, row) in rows.enumerated() {
                    for c in 0..<columns {
                        var cell = inline(c < row.count ? row[c] : "")
                        cell += AttributedString("\n")
                        cell[TableCellAttribute.self] = TableCell(table: table, row: r, column: c,
                                                                  columns: columns, header: r == 0)
                        out += cell
                    }
                }
                table += 1
            }
        }
        return out
    }

    private static func inline(_ text: String) -> AttributedString {
        var a = (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        ChatLine.autolink(&a)
        return a
    }

    private enum Block { case text(String), table([[String]]) }

    /// A table is a header row, a `|---|` separator, then rows starting with `|`.
    private static func blocks(_ body: String) -> [Block] {
        let lines = body.components(separatedBy: "\n")
        var out: [Block] = []
        var text: [String] = []
        var i = 0
        func flush(trailingNewline: Bool) {
            guard !text.isEmpty else { return }
            out.append(.text(text.joined(separator: "\n") + (trailingNewline ? "\n" : "")))
            text = []
        }
        while i < lines.count {
            if i + 1 < lines.count, isRow(lines[i]), isSeparator(lines[i + 1]) {
                flush(trailingNewline: true)
                var rows = [cells(lines[i])]
                i += 2
                while i < lines.count, isRow(lines[i]) { rows.append(cells(lines[i])); i += 1 }
                out.append(.table(rows))
                continue
            }
            text.append(lines[i])
            i += 1
        }
        flush(trailingNewline: false)
        return out
    }

    private static func isRow(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("|") && t.count > 1
    }

    private static func isSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("|"), t.contains("-") else { return false }
        return t.allSatisfy { "|-: ".contains($0) }
    }

    /// Escaped pipes stay in the cell text.
    private static func cells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|"), !t.hasSuffix("\\|") { t.removeLast() }
        var out: [String] = [], cur = "", escaped = false
        for ch in t {
            if escaped { cur.append(ch); escaped = false }
            else if ch == "\\" { escaped = true }
            else if ch == "|" { out.append(cur.trimmingCharacters(in: .whitespaces)); cur = "" }
            else { cur.append(ch) }
        }
        out.append(cur.trimmingCharacters(in: .whitespaces))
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

/// Turns the CLI's JSON entries (saved .jsonl or live stream-json) into
/// `ChatLine`s, skipping helper-agent and meta entries.
enum Transcript {
    static func load(_ url: URL) -> [ChatLine] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        var lines: [ChatLine] = []
        for raw in data.split(separator: UInt8(ascii: "\n")) {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(raw)) as? [String: Any] else { continue }
            if obj["isSidechain"] as? Bool == true { continue }
            switch obj["type"] as? String {
            case "user":
                if let t = userText(obj) {
                    let shown = Handoff.shown(t)
                    ChatLine.add(shown.map { [ChatLine(kind: .note, text: $0)] }
                                 ?? (t.hasPrefix(Triage.marker) ? Triage.lines(t) : [ChatLine(kind: .me, text: t)]),
                                 to: &lines)
                }
            case "assistant":
                ChatLine.add(assistantLines(obj), to: &lines)
            default: break
            }
        }
        return lines
    }

    /// `load`, off the main thread.
    static func loadDetached(_ url: URL) async -> [ChatLine] {
        await Task.detached(priority: .userInitiated) { load(url) }.value
    }

    /// A message's text: its string content, or each of its text blocks.
    static func textParts(_ message: [String: Any]) -> [String] {
        if let s = message["content"] as? String { return [s] }
        let blocks = message["content"] as? [[String: Any]] ?? []
        return blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
    }

    /// The person's own words; nil for tool results, harness notes and command echoes.
    static func userText(_ obj: [String: Any]) -> String? {
        if obj["isMeta"] as? Bool == true || obj["isSidechain"] as? Bool == true { return nil }
        guard let msg = obj["message"] as? [String: Any] else { return nil }
        let text = textParts(msg)
            .filter { !$0.hasPrefix("<") && !$0.hasPrefix("[Request interrupted") && !$0.hasPrefix("Caveat:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    static func assistantLines(_ obj: [String: Any]) -> [ChatLine] {
        guard let msg = obj["message"] as? [String: Any],
              let blocks = msg["content"] as? [[String: Any]] else { return [] }
        var out: [ChatLine] = []
        for b in blocks {
            switch b["type"] as? String {
            case "text":
                let t = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                for part in paragraphs(t) { out.append(ChatLine(kind: .agent, text: part)) }
            case "tool_use":
                out.append(ChatLine(kind: .step,
                                    text: toolSummary(b["name"] as? String ?? "tool",
                                                      b["input"] as? [String: Any] ?? [:])))
            default: break
            }
        }
        return out
    }

    /// Splits a reply into separate messages at blank lines, IM style. Code fences
    /// stay whole, a lead-in ending in ":" stays with what follows, and list items
    /// separated by blank lines stay one list.
    static func paragraphs(_ text: String) -> [String] {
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

    /// A messenger-style status line for a tool call, shown with no speaker name.
    static func toolSummary(_ name: String, _ input: [String: Any]) -> String {
        func str(_ k: String) -> String? {
            (input[k] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        func file(_ k: String) -> String { (str(k).map { ($0 as NSString).lastPathComponent }) ?? "a file" }
        func clip(_ s: String, _ n: Int = 70) -> String {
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
