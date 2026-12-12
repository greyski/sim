import Foundation

import SwiftUI

/// One immutable line in an IM window: the person's message, the agent's
/// message, a tool-activity status line, or an error. Markdown, autolinks and
/// any choices block are parsed once at init, never during view updates.
/// Identity is the generated `id`, so equal text never merges two lines.
struct ChatLine: Identifiable, Equatable {
    enum Kind { case me, agent, system, error }
    let id = UUID()
    let kind: Kind
    let text: String
    /// .me: "name: message". .agent: the message alone; the view adds the
    /// chat's screen name, which can arrive later. Nil when there's no text
    /// left (a message that was only a choices block).
    let rendered: AttributedString?
    let choices: Choices?

    /// The person's name on their own lines; a placeholder in the test sandbox.
    static let myName = Paths.sandbox == nil ? NSUserName() : "Me"

    /// `tint` colors the agent's screen name (one color per chat).
    init(kind: Kind, text: String, tint: Color = .orange) {
        self.kind = kind
        self.text = text
        switch kind {
        case .me:
            rendered = MessageHTML.decode(text) ?? ChatLine.markdown(text)
            choices = nil
        case .agent:
            let parts = Choices.split(text)
            choices = parts.choices
            rendered = parts.body.isEmpty ? nil : ChatLine.markdown(parts.body)
        case .system, .error:
            rendered = nil
            choices = nil
        }
    }

    static func == (a: ChatLine, b: ChatLine) -> Bool { a.id == b.id }

    /// Inline Markdown plus pipe tables; fonts are applied by the view.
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

    /// Splits a message into plain text and pipe tables (a header row, a
    /// `|---|` separator row, then body rows, each line starting with `|`).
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

    /// The cells of a `| a | b |` row, with escaped pipes kept as text.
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
    /// Absolute or ~ paths with at least two parts, like /Users/a/b.swift or ~/projects/x.
    private static let pathPattern = try? NSRegularExpression(
        pattern: #"(?<![\w/.~])(?:~/|/)(?:[\w.@+-]+/)*[\w.@+-]*[\w@+-]"#)

    /// Makes bare web addresses and existing file paths clickable; links
    /// the agent wrote in Markdown are left as they are.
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

    /// The bold, colored "name: " in front of a line.
    static func head(_ name: String, color: Color) -> AttributedString {
        var h = AttributedString(name + ": ")
        h.inlinePresentationIntent = .stronglyEmphasized
        h.foregroundColor = color
        return h
    }
}

/// Converts agent CLI JSON entries, from saved .jsonl transcripts or the
/// live stream-json output, into `ChatLine`s. Sidechain (helper-agent) and
/// meta entries are skipped; tool calls become short plain-language status
/// lines. Stateless and safe to call from any thread.
enum Transcript {
    /// The history of a saved session, oldest first.
    static func load(_ url: URL, tint: Color = .orange) -> [ChatLine] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        var lines: [ChatLine] = []
        for raw in data.split(separator: UInt8(ascii: "\n")) {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(raw)) as? [String: Any] else { continue }
            if obj["isSidechain"] as? Bool == true { continue }
            switch obj["type"] as? String {
            case "user":
                if let t = userText(obj) {
                    lines.append(t.hasPrefix(Merger.marker) ? ChatLine(kind: .system, text: Merger.shown(t))
                                                            : ChatLine(kind: .me, text: t))
                }
            case "assistant":
                lines += assistantLines(obj, tint: tint)
            default: break
            }
        }
        return lines
    }

    /// The person's own words in a user entry; nil for tool results, harness
    /// notes, slash-command echoes and other meta entries.
    static func userText(_ obj: [String: Any]) -> String? {
        if obj["isMeta"] as? Bool == true || obj["isSidechain"] as? Bool == true { return nil }
        guard let msg = obj["message"] as? [String: Any] else { return nil }
        var parts: [String] = []
        if let s = msg["content"] as? String {
            parts = [s]
        } else if let blocks = msg["content"] as? [[String: Any]] {
            for b in blocks where b["type"] as? String == "text" {
                if let t = b["text"] as? String { parts.append(t) }
            }
        }
        let text = parts
            .filter { !$0.hasPrefix("<") && !$0.hasPrefix("[Request interrupted") && !$0.hasPrefix("Caveat:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Text and tool activity in an assistant message.
    static func assistantLines(_ obj: [String: Any], tint: Color = .orange) -> [ChatLine] {
        guard let msg = obj["message"] as? [String: Any],
              let blocks = msg["content"] as? [[String: Any]] else { return [] }
        var out: [ChatLine] = []
        for b in blocks {
            switch b["type"] as? String {
            case "text":
                let t = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { out.append(ChatLine(kind: .agent, text: t, tint: tint)) }
            case "tool_use":
                out.append(ChatLine(kind: .system,
                                    text: toolSummary(b["name"] as? String ?? "tool",
                                                      b["input"] as? [String: Any] ?? [:])))
            default: break
            }
        }
        return out
    }

    /// A short, plain description of a tool call, like a messenger status line.
    /// Stands alone, with no speaker name in front.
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
