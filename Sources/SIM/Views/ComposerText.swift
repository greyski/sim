import AppKit
import SIMCore
import SwiftUI

/// The message box, an `NSTextView` in a scroll view that grows up to `maxLines`.
/// Return sends; Shift- or Option-Return inserts a line break. Escape and the Up and
/// Down arrows go to their handlers first. Dropped files become attachments. Clearing the text reapplies the conversation's sticky style.
struct ComposerText: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    var placeholder: String
    var enabled: Bool
    var cursor: NSColor = .controlAccentColor
    var minLines = 4
    var maxLines = 10
    /// Rich text in the formatting toolbar's base font.
    var rich = false
    var format: FormatController? = nil
    var onSubmit: () -> Void
    var onFiles: ([URL]) -> Void
    /// Given long pasted text, returns what to insert in its place.
    var onLongPaste: ((String) -> String)? = nil
    /// Escape; returns whether it was handled.
    var onEscape: (() -> Bool)? = nil
    /// Up (true) or Down (false); returns replacement text, or nil to move the caret.
    var onArrow: ((Bool) -> String?)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let tv = ComposerTextView()
        tv.delegate = context.coordinator
        tv.coordinator = context.coordinator
        tv.isRichText = rich
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.font = ComposerText.baseFont(rich)
        tv.textColor = .labelColor
        tv.insertionPointColor = cursor
        tv.textContainerInset = NSSize(width: 0, height: 0)
        tv.textContainer?.lineFragmentPadding = 0
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.registerForDraggedTypes([.fileURL])
        scroll.documentView = tv
        context.coordinator.textView = tv
        format?.textView = tv
        Task { @MainActor in tv.window?.makeFirstResponder(tv) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? ComposerTextView else { return }
        if tv.string != text {
            tv.string = text
            if text.isEmpty { format?.restoreStyle() }
            context.coordinator.measure()
        }
        if tv.placeholder != placeholder { tv.placeholder = placeholder; tv.needsDisplay = true }
        if tv.insertionPointColor != cursor { tv.insertionPointColor = cursor }
        if tv.isEditable != enabled { tv.isEditable = enabled; tv.isSelectable = enabled }
        if tv.isRichText != rich {
            tv.isRichText = rich
            let plain: [NSAttributedString.Key: Any] = [.font: ComposerText.baseFont(rich),
                                                        .foregroundColor: NSColor.labelColor]
            tv.textStorage?.setAttributes(plain, range: NSRange(location: 0, length: tv.string.utf16.count))
            tv.typingAttributes = plain
            if rich { format?.restoreStyle() }
            context.coordinator.measure()
        }
        if let format, format.textView !== tv { format.textView = tv }
    }

    static func baseFont(_ rich: Bool) -> NSFont {
        rich ? FormatController.baseFont : .preferredFont(forTextStyle: .body)
    }

    /// Syncs text to the binding, measures height, and maps Return keys.
    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerText
        weak var textView: ComposerTextView?
        init(_ p: ComposerText) { parent = p }

        func textViewDidChangeSelection(_ n: Notification) {
            parent.format?.refresh()
        }

        func textDidChange(_ n: Notification) {
            guard let tv = textView else { return }
            if parent.text != tv.string { parent.text = tv.string }
            measure()
        }

        /// Text height clamped to minLines...maxLines lines; written only on change.
        func measure() {
            guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
            lm.ensureLayout(for: tc)
            let line = lm.defaultLineHeight(for: tv.font ?? .systemFont(ofSize: 13))
            let used = max(lm.usedRect(for: tc).height, line * CGFloat(parent.minLines))
            let h = min(used, line * CGFloat(parent.maxLines)).rounded(.up)
            if abs(h - parent.height) > 0.5 {
                Task { @MainActor in self.parent.height = h }
            }
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            if sel == #selector(NSResponder.cancelOperation(_:)), parent.onEscape?() == true { return true }
            if sel == #selector(NSResponder.moveUp(_:)) || sel == #selector(NSResponder.moveDown(_:)),
               let text = parent.onArrow?(sel == #selector(NSResponder.moveUp(_:))) {
                tv.string = text
                tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
                textDidChange(Notification(name: NSText.didChangeNotification))
                return true
            }
            if sel == #selector(NSResponder.insertNewline(_:)) {
                let mods = NSApp.currentEvent?.modifierFlags ?? []
                if mods.contains(.shift) || mods.contains(.option) {
                    tv.insertNewlineIgnoringFieldEditor(nil)
                } else {
                    parent.onSubmit()
                }
                return true
            }
            if sel == #selector(NSResponder.insertLineBreak(_:)) ||
               sel == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
                tv.insertNewlineIgnoringFieldEditor(nil)
                return true
            }
            return false
        }
    }
}

/// Draws its own placeholder, pastes plain text (long text as a short stand-in), and turns
/// dropped file URLs into attachments.
final class ComposerTextView: NSTextView {
    var placeholder = ""
    weak var coordinator: ComposerText.Coordinator?

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.placeholderTextColor,
        ]
        let origin = NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0),
                             y: textContainerInset.height)
        (placeholder as NSString).draw(at: origin, withAttributes: attrs)
    }

    override func paste(_ sender: Any?) {
        if let text = NSPasteboard.general.string(forType: .string), PastedText.isLong(text),
           let shorten = coordinator?.parent.onLongPaste {
            insertText(shorten(text), replacementRange: selectedRange())
        } else {
            pasteAsPlainText(sender)
        }
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                          options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty, let c = coordinator {
            c.parent.onFiles(urls)
            return true
        }
        return super.performDragOperation(sender)
    }
}
