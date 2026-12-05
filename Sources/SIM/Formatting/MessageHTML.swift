import AppKit
import SwiftUI

/// Encodes and decodes Classic Mode formatting as simple HTML.
///
/// A formatted message is sent (and stored in history) wrapped in
/// `<HTML><BODY>…</BODY></HTML>` using a small tag subset: `B`, `I`, `U`,
/// `BR`, `A HREF`, and `FONT` with `COLOR`, `BACK`, and `SIZE` (1–7). Plain
/// messages stay plain; the wrapper is what marks a line as formatted when the
/// transcript renders it. Text after the closing wrapper (such as an
/// attachment list) is appended unformatted. System (catalog) colors are never
/// encoded, since they resolve per appearance rather than being a chosen
/// color. White text with no background is rendered in the default color so it
/// stays readable on the white transcript.
enum MessageHTML {
    static let open = "<HTML><BODY>", close = "</BODY></HTML>"

    /// The seven classic font sizes, in points; SIZE=2 is the normal size.
    static let sizes: [CGFloat] = [11, 15, 18, 21, 26, 32, 42]
    static let normal = 2
    /// The 1-based size index closest to a point size.
    static func sizeIndex(_ pt: CGFloat) -> Int {
        (sizes.enumerated().min { abs($0.element - pt) < abs($1.element - pt) }?.offset ?? 1) + 1
    }

    // MARK: Composer → message

    /// Nil when nothing is formatted, so the message goes as plain text.
    static func encode(_ s: NSAttributedString) -> String? {
        var out = "", styled = false
        let fm = NSFontManager.shared
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { a, r, _ in
            let text = (s.string as NSString).substring(with: r)
            var open = "", close = ""
            func wrap(_ o: String, _ c: String) { open += o; close = c + close }
            if let url = a[.link] { wrap("<A HREF=\"\(escape("\(url)"))\">", "</A>") }
            var font = ""
            if let c = hex(a[.foregroundColor]), c != "#000000" { font += " COLOR=\"\(c)\"" }
            if let b = hex(a[.backgroundColor]) { font += " BACK=\"\(b)\"" }
            let f = a[.font] as? NSFont
            if let f, sizeIndex(f.pointSize) != normal { font += " SIZE=\(sizeIndex(f.pointSize))" }
            if !font.isEmpty { wrap("<FONT\(font)>", "</FONT>") }
            let traits = f.map { fm.traits(of: $0) } ?? []
            if traits.contains(.boldFontMask) { wrap("<B>", "</B>") }
            if traits.contains(.italicFontMask) { wrap("<I>", "</I>") }
            if ((a[.underlineStyle] as? Int) ?? 0) != 0 { wrap("<U>", "</U>") }
            if !open.isEmpty { styled = true }
            out += open + escape(text).replacingOccurrences(of: "\n", with: "<BR>") + close
        }
        return styled ? open + out + close : nil
    }

    /// `#RRGGBB` for a chosen color; nil for system colors.
    private static func hex(_ v: Any?) -> String? {
        guard let raw = v as? NSColor, raw.type != .catalog,
              let c = raw.usingColorSpace(.sRGB) else { return nil }
        func h(_ x: CGFloat) -> String { String(format: "%02X", Int((x * 255).rounded())) }
        return "#" + h(c.redComponent) + h(c.greenComponent) + h(c.blueComponent)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    // MARK: Message → transcript

    /// The message without its markup, for titles and summaries.
    static func plain(_ text: String) -> String {
        guard let d = decode(text) else { return text }
        return String(d.characters)
    }

    /// The formatted message, or nil if it isn't one of ours.
    static func decode(_ text: String) -> AttributedString? {
        guard text.hasPrefix(open), let end = text.range(of: close) else { return nil }
        var out = parse(String(text[text.index(text.startIndex, offsetBy: open.count)..<end.lowerBound]))
        let rest = text[end.upperBound...]
        if !rest.isEmpty { out += AttributedString(String(rest)) }
        return out
    }

    private struct FontTag { var color: Color?; var back: Color?; var size: Int? }

    /// Tolerant tag walker: unknown tags are skipped, unbalanced closes ignored.
    private static func parse(_ s: String) -> AttributedString {
        var out = AttributedString()
        var b = 0, i = 0, u = 0
        var fonts: [FontTag] = [], links: [URL?] = []

        func emit(_ text: String) {
            guard !text.isEmpty else { return }
            var a = AttributedString(text)
            let color = fonts.last { $0.color != nil }?.color
            let back = fonts.last { $0.back != nil }?.back
            let size = fonts.last { $0.size != nil }?.size
            if let size, size != normal {
                var f = Font.custom("Times New Roman", size: sizes[max(0, min(6, size - 1))])
                if b > 0 { f = f.bold() }
                if i > 0 { f = f.italic() }
                a.font = f
                a[FontSizeAttribute.self] = sizes[max(0, min(6, size - 1))]
            } else {
                var intent: InlinePresentationIntent = []
                if b > 0 { intent.insert(.stronglyEmphasized) }
                if i > 0 { intent.insert(.emphasized) }
                if !intent.isEmpty { a.inlinePresentationIntent = intent }
            }
            if u > 0 { a.underlineStyle = .single }
            if let color, !(back == nil && color == Color(hex: 0xFFFFFF)) { a.foregroundColor = color }
            if let back { a.backgroundColor = back }
            if let link = links.last(where: { $0 != nil }) ?? nil { a.link = link }
            out += a
        }

        var idx = s.startIndex
        while idx < s.endIndex {
            if s[idx] == "<", let gt = s[idx...].firstIndex(of: ">") {
                let tag = String(s[s.index(after: idx)..<gt])
                idx = s.index(after: gt)
                switch tag.split(separator: " ").first.map({ $0.uppercased() }) ?? "" {
                case "B": b += 1
                case "/B": b = max(0, b - 1)
                case "I": i += 1
                case "/I": i = max(0, i - 1)
                case "U": u += 1
                case "/U": u = max(0, u - 1)
                case "BR", "BR/": emit("\n")
                case "FONT":
                    fonts.append(FontTag(color: attr(tag, "COLOR").flatMap(color),
                                         back: attr(tag, "BACK").flatMap(color),
                                         size: attr(tag, "SIZE").flatMap { Int($0) }))
                case "/FONT": _ = fonts.popLast()
                case "A": links.append(attr(tag, "HREF").flatMap { URL(string: unescape($0)) })
                case "/A": _ = links.popLast()
                default: break
                }
            } else {
                let next = s[s.index(after: idx)...].firstIndex(of: "<") ?? s.endIndex
                emit(unescape(String(s[idx..<next])))
                idx = next
            }
        }
        return out
    }

    /// `NAME="value"` or `NAME=value` inside a tag.
    private static func attr(_ tag: String, _ name: String) -> String? {
        guard let r = tag.range(of: name + "=", options: .caseInsensitive) else { return nil }
        var v = tag[r.upperBound...]
        if v.first == "\"" {
            v = v.dropFirst()
            return String(v.prefix { $0 != "\"" })
        }
        return String(v.prefix { $0 != " " })
    }

    private static func color(_ s: String) -> Color? {
        guard s.hasPrefix("#"), let n = UInt32(s.dropFirst(), radix: 16) else { return nil }
        return Color(hex: n)
    }
}
