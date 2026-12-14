import AppKit
import SwiftUI

/// A Classic Mode point size carried on decoded messages.
enum FontSizeAttribute: AttributedStringKey {
    typealias Value = CGFloat
    static let name = "SIMFontSize"
}

/// Marks a run as a table cell. Each cell ends with its own newline.
struct TableCell: Hashable {
    let table: Int
    let row: Int
    let column: Int
    let columns: Int
    let header: Bool
}

enum TableCellAttribute: AttributedStringKey {
    typealias Value = TableCell
    static let name = "SIMTableCell"
}

/// The Markdown block a run belongs to. `id` tells neighboring blocks apart.
struct MessageBlock: Hashable {
    enum Kind: Hashable {
        case paragraph
        case heading(Int)
        /// `marker` is true when the block's first line starts with a marker and a tab.
        case item(depth: Int, marker: Bool)
        case quote
        case code
        case rule
    }
    let kind: Kind
    let id: Int
}

enum MessageBlockAttribute: AttributedStringKey {
    typealias Value = MessageBlock
    static let name = "SIMMessageBlock"
}

/// Converts a chat line's `AttributedString` into what the AppKit text view
/// draws. Uncolored text uses the label color so it follows dark mode.
@MainActor
enum RichText {
    static func ns(_ s: AttributedString, base: NSFont) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var tables: [Int: NSTextTable] = [:]
        var blocks: [TableCell: NSTextTableBlock] = [:]
        let fm = NSFontManager.shared
        for run in s.runs {
            var font = base
            if let pt = run[FontSizeAttribute.self] { font = NSFont(descriptor: base.fontDescriptor, size: pt) ?? base }
            let intent = run.inlinePresentationIntent ?? []
            let block = run[MessageBlockAttribute.self]
            if intent.contains(.code) { font = .monospacedSystemFont(ofSize: font.pointSize * 0.95, weight: .regular) }
            let cell = run[TableCellAttribute.self]
            if intent.contains(.stronglyEmphasized) || cell?.header == true { font = fm.convert(font, toHaveTrait: .boldFontMask) }
            if intent.contains(.emphasized) { font = fm.convert(font, toHaveTrait: .italicFontMask) }
            switch block?.kind {
            case .heading(let level):
                let scale: CGFloat = level <= 1 ? 1.3 : level == 2 ? 1.15 : 1
                font = fm.convert(NSFont(descriptor: font.fontDescriptor, size: font.pointSize * scale) ?? font,
                                  toHaveTrait: .boldFontMask)
            case .code:
                font = .monospacedSystemFont(ofSize: base.pointSize * 0.9, weight: .regular)
            case .rule:
                font = NSFont(descriptor: base.fontDescriptor, size: 1) ?? font
            default:
                break
            }

            var a: [NSAttributedString.Key: Any] = [.font: font]
            a[.foregroundColor] = run.foregroundColor.map { NSColor($0) }
                ?? (block?.kind == .quote ? NSColor.secondaryLabelColor : NSColor.labelColor)
            if let back = run.backgroundColor { a[.backgroundColor] = NSColor(back) }
            if run.underlineStyle != nil { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if intent.contains(.strikethrough) { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { a[.link] = link }
            if let block { a[blockKey] = block }
            if let cell {
                let table = tables[cell.table] ?? {
                    let t = NSTextTable()
                    t.numberOfColumns = cell.columns
                    t.collapsesBorders = true
                    t.hidesEmptyCells = false
                    // At full width the right border gets clipped.
                    t.setWidth(1, type: .absoluteValueType, for: .margin, edge: .maxX)
                    t.setWidth(1, type: .absoluteValueType, for: .margin, edge: .maxY)
                    tables[cell.table] = t
                    return t
                }()
                let block = blocks[cell] ?? {
                    let b = NSTextTableBlock(table: table, startingRow: cell.row, rowSpan: 1,
                                             startingColumn: cell.column, columnSpan: 1)
                    b.setWidth(0.5, type: .absoluteValueType, for: .border)
                    b.setBorderColor(.separatorColor)
                    b.setWidth(4, type: .absoluteValueType, for: .padding, edge: .minY)
                    b.setWidth(4, type: .absoluteValueType, for: .padding, edge: .maxY)
                    b.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minX)
                    b.setWidth(8, type: .absoluteValueType, for: .padding, edge: .maxX)
                    if cell.header { b.backgroundColor = .quaternaryLabelColor }
                    blocks[cell] = b
                    return b
                }()
                let p = NSMutableParagraphStyle()
                p.textBlocks = [block]
                p.hyphenationFactor = 0
                p.lineBreakMode = .byWordWrapping
                a[.paragraphStyle] = p
            }
            out.append(NSAttributedString(string: String(s[run.range].characters), attributes: a))
        }
        styleParagraphs(out, size: base.pointSize)
        out.removeAttribute(blockKey, range: NSRange(location: 0, length: out.length))
        return out
    }

    private static let blockKey = NSAttributedString.Key("SIMMessageBlock")

    /// Sets each Markdown block paragraph's indents, spacing and box. Space goes above
    /// a block's first line only, and never above the message's first line.
    private static func styleParagraphs(_ out: NSMutableAttributedString, size: CGFloat) {
        let text = out.string as NSString
        var boxes: [Int: NSTextBlock] = [:]
        var previous: MessageBlock?
        var location = 0
        while location < text.length {
            let range = text.paragraphRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(range)
            guard let block = out.attribute(blockKey, at: range.location, effectiveRange: nil) as? MessageBlock else {
                previous = nil
                continue
            }
            let starts = previous != block
            let space = starts && range.location > 0
            let p = NSMutableParagraphStyle()
            switch block.kind {
            case .paragraph:
                if space { p.paragraphSpacingBefore = size * 0.5 }
            case .heading:
                if space { p.paragraphSpacingBefore = size * 0.8 }
            case .item(let depth, let marker):
                if space {
                    if case .item = previous?.kind { p.paragraphSpacingBefore = size * 0.2 }
                    else { p.paragraphSpacingBefore = size * 0.5 }
                }
                let indent = CGFloat(depth) * size * 1.3 + size * 1.6
                p.headIndent = indent
                p.firstLineHeadIndent = starts && marker ? indent - size * 1.6 : indent
                p.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
                p.defaultTabInterval = size * 2
            case .quote, .code, .rule:
                let box = boxes[block.id] ?? {
                    let b = NSTextBlock()
                    b.setContentWidth(100, type: .percentageValueType)
                    if space { b.setWidth(size * 0.5, type: .absoluteValueType, for: .margin, edge: .minY) }
                    switch block.kind {
                    case .quote:
                        b.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
                        b.setBorderColor(.tertiaryLabelColor, for: .minX)
                        b.setWidth(size * 0.7, type: .absoluteValueType, for: .padding, edge: .minX)
                    case .code:
                        b.backgroundColor = codeBackground
                        b.setWidth(size * 0.4, type: .absoluteValueType, for: .padding, edge: .minY)
                        b.setWidth(size * 0.4, type: .absoluteValueType, for: .padding, edge: .maxY)
                        b.setWidth(size * 0.6, type: .absoluteValueType, for: .padding, edge: .minX)
                        b.setWidth(size * 0.6, type: .absoluteValueType, for: .padding, edge: .maxX)
                    default:
                        b.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
                        b.setBorderColor(.separatorColor, for: .maxY)
                        b.setWidth(size * 0.5, type: .absoluteValueType, for: .margin, edge: .minY)
                        b.setWidth(size * 0.4, type: .absoluteValueType, for: .margin, edge: .maxY)
                    }
                    // At full width the right edge gets clipped.
                    b.setWidth(1, type: .absoluteValueType, for: .margin, edge: .maxX)
                    boxes[block.id] = b
                    return b
                }()
                p.textBlocks = [box]
                if block.kind == .code { p.lineBreakMode = .byCharWrapping }
            }
            if location < text.length,
               (out.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?
                   .textBlocks.first is NSTextTableBlock {
                p.paragraphSpacing = size * 0.5
            }
            out.addAttribute(.paragraphStyle, value: p, range: range)
            previous = block
        }
    }

    /// A faint tint of the text color, so code boxes read in light and dark.
    private static let codeBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.05)
    }
}
