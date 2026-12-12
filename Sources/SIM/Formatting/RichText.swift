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
            if intent.contains(.code) { font = .monospacedSystemFont(ofSize: font.pointSize * 0.95, weight: .regular) }
            let cell = run[TableCellAttribute.self]
            if intent.contains(.stronglyEmphasized) || cell?.header == true { font = fm.convert(font, toHaveTrait: .boldFontMask) }
            if intent.contains(.emphasized) { font = fm.convert(font, toHaveTrait: .italicFontMask) }

            var a: [NSAttributedString.Key: Any] = [.font: font]
            a[.foregroundColor] = run.foregroundColor.map { NSColor($0) } ?? NSColor.labelColor
            if let back = run.backgroundColor { a[.backgroundColor] = NSColor(back) }
            if run.underlineStyle != nil { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if intent.contains(.strikethrough) { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { a[.link] = link }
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
        return out
    }
}
