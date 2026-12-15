import Foundation

/// One block of a Markdown message, with its inline styling (bold, italics,
/// code, links) kept in the attributed text.
public enum MarkdownBlock: Hashable, Sendable {
    case paragraph(AttributedString)
    case heading(level: Int, AttributedString)
    /// A list item. `marker` is "•" or "3.", empty for an item's later paragraphs;
    /// `depth` is 0 for a top-level list.
    case item(marker: String, depth: Int, AttributedString)
    case quote(AttributedString)
    case code(String)
    case rule
    /// Rows of cells; the first row is the header.
    case table([[AttributedString]])

    /// Splits a message into blocks. Single line breaks are kept, as in a chat,
    /// rather than folded into spaces.
    public static func parse(_ source: String) -> [MarkdownBlock] {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: true, interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible)
        guard let doc = try? AttributedString(markdown: keepingLineBreaks(source), options: options) else {
            return [.paragraph(AttributedString(source))]
        }
        var out: [MarkdownBlock] = []
        var table: (id: Int, rows: [[AttributedString]], row: Int)?
        var lastItem: Int?

        func endTable() {
            if let t = table { out.append(.table(t.rows)) }
            table = nil
        }

        for (intent, range) in doc.runs[\.presentationIntent] {
            var text = AttributedString(doc[range])
            text.presentationIntent = nil
            let parts = intent?.components ?? []

            if let cell = parts.firstIndex(where: { if case .tableCell = $0.kind { true } else { false } }),
               case .tableCell(let column) = parts[cell].kind {
                let row = parts.indices.contains(cell + 1) ? parts[cell + 1].identity : 0
                let id = parts.first { if case .table = $0.kind { true } else { false } }?.identity ?? 0
                if table?.id != id { endTable() }
                var t = table ?? (id, [], -1)
                if t.row != row { t.rows.append([]); t.row = row }
                // Empty cells have no run, so pad up to this cell's column.
                let last = t.rows.count - 1
                while t.rows[last].count < column { t.rows[last].append(AttributedString()) }
                t.rows[last].append(text)
                table = t
                continue
            }
            endTable()

            guard let first = parts.first else {
                out.append(.paragraph(text))
                continue
            }
            switch first.kind {
            case .header(let level):
                out.append(.heading(level: level, text))
            case .codeBlock:
                out.append(.code(String(text.characters).trimmingCharacters(in: .newlines)))
            case .thematicBreak:
                out.append(.rule)
            default:
                // Components run innermost first, so an item's list comes right after it.
                let isItem: (PresentationIntent.IntentType) -> Bool = { if case .listItem = $0.kind { true } else { false } }
                if let i = parts.firstIndex(where: isItem), case .listItem(let n) = parts[i].kind {
                    let ordered = i + 1 < parts.count && parts[i + 1].kind == .orderedList
                    let marker = lastItem == parts[i].identity ? "" : ordered ? "\(n)." : "•"
                    lastItem = parts[i].identity
                    out.append(.item(marker: marker, depth: parts.filter(isItem).count - 1, text))
                } else if parts.contains(where: { $0.kind == .blockQuote }) {
                    out.append(.quote(text))
                } else {
                    out.append(.paragraph(text))
                }
            }
        }
        endTable()
        return out
    }

    /// Turns single line breaks into hard breaks, outside code fences and tables.
    static func keepingLineBreaks(_ source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        var out: [String] = []
        var fenced = false
        for (i, line) in lines.enumerated() {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") || t.hasPrefix("~~~") { fenced.toggle() }
            let next = i + 1 < lines.count ? lines[i + 1].trimmingCharacters(in: .whitespaces) : ""
            let breaks = !fenced && !t.isEmpty && !next.isEmpty && !t.hasPrefix("|") && !t.hasPrefix("```")
                && !t.hasPrefix("#") && !next.hasPrefix("```")
            out.append(breaks && !line.hasSuffix("  ") ? line + "  " : line)
        }
        return out.joined(separator: "\n")
    }
}
