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
    /// When it was said, if the history records it; places reports SIM keeps outside the history.
    var at: Date?

    init(kind: Kind, text: String, at: Date? = nil) {
        self.kind = kind
        self.text = text
        self.at = at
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

    /// Puts each of `extra` (dated, oldest first) before the first dated line that
    /// came after it; undated lines keep their place.
    static func merge(_ extra: [ChatLine], into lines: [ChatLine]) -> [ChatLine] {
        guard !extra.isEmpty else { return lines }
        var out: [ChatLine] = []
        var rest = extra[...]
        for l in lines {
            if let t = l.at {
                while let e = rest.first, let et = e.at, et < t { out.append(e); rest = rest.dropFirst() }
            }
            out.append(l)
        }
        return out + rest
    }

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

/// The person using SIM, as named in chats and titles.
enum Me {
    /// Their own lines in chats.
    static let name = Paths.sandbox == nil ? NSUserName() : "Me"
    /// The friendly first name for titles ("Grey's Buddy List"), on the Mac and the phone.
    static let firstName: String = {
        guard Paths.sandbox == nil else { return "Me" }
        return NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName()
    }()
}
