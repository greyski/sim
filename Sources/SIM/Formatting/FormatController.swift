import AppKit
import SwiftUI

/// Applies Classic formatting toolbar actions to the composer's text view and
/// publishes bold/italic/underline at the cursor so toolbar buttons show their
/// pressed state.
///
/// An action with a selection restyles the selected text (undoably); with no
/// selection it changes the typing attributes. As in classic messengers, typing-attribute
/// changes are sticky per conversation: they become that chat's style for every
/// message until changed. The sticky style is held in memory until the chat has
/// a session id, then persisted in `UserDefaults` under that id as plain values
/// (size, traits, hex colors), and reapplied whenever the text view is attached
/// or the composer is cleared after a send. Main-actor only; holds the text
/// view weakly.
@MainActor
@Observable
final class FormatController {
    @ObservationIgnored weak var textView: NSTextView? {
        didSet { if textView !== oldValue { restoreStyle() } }
    }
    /// The chat's session id, once it has one.
    @ObservationIgnored var chatKey: () -> String? = { nil }
    /// This chat's sticky typing attributes.
    @ObservationIgnored private var sticky: [NSAttributedString.Key: Any]?
    private(set) var bold = false
    private(set) var italic = false
    private(set) var underline = false

    static var baseFont: NSFont {
        NSFont(name: "Times New Roman", size: MessageHTML.sizes[MessageHTML.normal - 1])
            ?? .systemFont(ofSize: MessageHTML.sizes[MessageHTML.normal - 1])
    }

    /// Attributes at the start of the selection, or what typing will use.
    private var current: [NSAttributedString.Key: Any] {
        guard let tv = textView else { return [:] }
        let r = tv.selectedRange()
        if r.length > 0, let ts = tv.textStorage, r.location < ts.length {
            return ts.attributes(at: r.location, effectiveRange: nil)
        }
        return tv.typingAttributes
    }

    /// Re-reads the trait state at the cursor, publishing only changes.
    func refresh() {
        let a = current
        let traits = (a[.font] as? NSFont).map { NSFontManager.shared.traits(of: $0) } ?? []
        let b = traits.contains(.boldFontMask), i = traits.contains(.italicFontMask)
        let u = ((a[.underlineStyle] as? Int) ?? 0) != 0
        if b != bold { bold = b }
        if i != italic { italic = i }
        if u != underline { underline = u }
    }

    /// Changes the selection, or the typing style when nothing is selected.
    private func edit(_ change: (inout [NSAttributedString.Key: Any]) -> Void) {
        guard let tv = textView, tv.isEditable else { return }
        let r = tv.selectedRange()
        if r.length == 0 {
            var a = tv.typingAttributes
            change(&a)
            tv.typingAttributes = a
            sticky = a
            saveStyle()
        } else if let ts = tv.textStorage, tv.shouldChangeText(in: r, replacementString: nil) {
            ts.beginEditing()
            ts.enumerateAttributes(in: r) { attrs, sub, _ in
                var a = attrs
                change(&a)
                ts.setAttributes(a, range: sub)
            }
            ts.endEditing()
            tv.didChangeText()
        }
        tv.window?.makeFirstResponder(tv)
        refresh()
    }

    private static func font(_ a: [NSAttributedString.Key: Any]) -> NSFont {
        a[.font] as? NSFont ?? baseFont
    }

    private func trait(_ t: NSFontTraitMask, on: Bool) {
        edit { a in
            let fm = NSFontManager.shared, f = Self.font(a)
            a[.font] = on ? fm.convert(f, toHaveTrait: t) : fm.convert(f, toNotHaveTrait: t)
        }
    }

    func toggleBold() { trait(.boldFontMask, on: !bold) }
    func toggleItalic() { trait(.italicFontMask, on: !italic) }
    func toggleUnderline() {
        let on = !underline
        edit { $0[.underlineStyle] = on ? NSUnderlineStyle.single.rawValue : nil }
    }

    /// Nil restores the default color.
    func textColor(_ c: NSColor?) { edit { $0[.foregroundColor] = c } }
    func backColor(_ c: NSColor?) { edit { $0[.backgroundColor] = c } }

    /// Moves one size step smaller (-1) or larger (+1); nil resets to normal.
    func size(step: Int?) {
        edit { a in
            let f = Self.font(a)
            let i = step.map { max(1, min(7, MessageHTML.sizeIndex(f.pointSize) + $0)) } ?? MessageHTML.normal
            a[.font] = NSFontManager.shared.convert(f, toSize: MessageHTML.sizes[i - 1])
        }
    }

    func insert(_ s: String) {
        guard let tv = textView, tv.isEditable else { return }
        tv.window?.makeFirstResponder(tv)
        tv.insertText(s, replacementRange: tv.selectedRange())
    }

    /// Asks for a URL; links the selection, or inserts the URL as its own text.
    func link() {
        guard let tv = textView, tv.isEditable, let w = tv.window else { return }
        let r = tv.selectedRange()
        let alert = NSAlert()
        alert.messageText = "Insert Link"
        alert.informativeText = r.length > 0 ? "Link the selected text to:" : "Web address:"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "https://"
        alert.accessoryView = field
        alert.addButton(withTitle: "Insert")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: w) { resp in
            MainActor.assumeIsolated {
                var s = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard resp == .alertFirstButtonReturn, !s.isEmpty else { return }
                if !s.contains("://") && !s.hasPrefix("mailto:") { s = "https://" + s }
                guard let url = URL(string: s) else { return }
                w.makeFirstResponder(tv)
                if r.length > 0 {
                    tv.setSelectedRange(r)
                    self.edit { $0[.link] = url }
                } else if tv.shouldChangeText(in: r, replacementString: s) {
                    let text = NSMutableAttributedString(string: s, attributes: tv.typingAttributes)
                    text.addAttribute(.link, value: url, range: NSRange(location: 0, length: text.length))
                    tv.textStorage?.replaceCharacters(in: r, with: text)
                    tv.didChangeText()
                }
            }
        }
    }

    // MARK: Sticky style

    private static func defaultsKey(_ id: String) -> String { "classicStyle." + id }

    /// Stores the sticky style as plain values: sizes, traits, hex colors.
    func saveStyle() {
        guard let a = sticky, let id = chatKey() else { return }
        let f = a[.font] as? NSFont ?? Self.baseFont
        let traits = NSFontManager.shared.traits(of: f)
        var d: [String: Any] = [
            "size": f.pointSize,
            "bold": traits.contains(.boldFontMask),
            "italic": traits.contains(.italicFontMask),
            "underline": ((a[.underlineStyle] as? Int) ?? 0) != 0,
        ]
        func hex(_ v: Any?) -> String? {
            guard let raw = v as? NSColor, raw.type != .catalog,
                  let c = raw.usingColorSpace(.sRGB) else { return nil }
            return String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                          Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }
        d["color"] = hex(a[.foregroundColor])
        d["back"] = hex(a[.backgroundColor])
        UserDefaults.standard.set(d, forKey: Self.defaultsKey(id))
    }

    /// Loads the saved sticky style if needed and applies it as the typing attributes.
    func restoreStyle() {
        guard let tv = textView, tv.isRichText else { return }
        if sticky == nil, let id = chatKey(),
           let d = UserDefaults.standard.dictionary(forKey: Self.defaultsKey(id)) {
            let fm = NSFontManager.shared
            var f = Self.baseFont
            if let s = d["size"] as? CGFloat { f = fm.convert(f, toSize: s) }
            if d["bold"] as? Bool == true { f = fm.convert(f, toHaveTrait: .boldFontMask) }
            if d["italic"] as? Bool == true { f = fm.convert(f, toHaveTrait: .italicFontMask) }
            var a = tv.typingAttributes
            a[.font] = f
            a[.underlineStyle] = d["underline"] as? Bool == true ? NSUnderlineStyle.single.rawValue : nil
            func color(_ v: Any?) -> NSColor? {
                (v as? String).flatMap { UInt32($0, radix: 16) }.map { NSColor(Color(hex: $0)) }
            }
            a[.foregroundColor] = color(d["color"])
            a[.backgroundColor] = color(d["back"])
            sticky = a
        }
        if let sticky { tv.typingAttributes = sticky }
        refresh()
    }

    /// The trimmed message as message HTML, or nil if nothing in it is formatted.
    /// Also persists the sticky style, since the chat may have gained a session id.
    func html() -> String? {
        saveStyle()
        guard let tv = textView else { return nil }
        let s = tv.attributedString()
        let ns = s.string as NSString
        let ws = CharacterSet.whitespacesAndNewlines
        var lo = 0, hi = ns.length
        while lo < hi, let u = UnicodeScalar(ns.character(at: lo)), ws.contains(u) { lo += 1 }
        while hi > lo, let u = UnicodeScalar(ns.character(at: hi - 1)), ws.contains(u) { hi -= 1 }
        guard hi > lo else { return nil }
        return MessageHTML.encode(s.attributedSubstring(from: NSRange(location: lo, length: hi - lo)))
    }
}
