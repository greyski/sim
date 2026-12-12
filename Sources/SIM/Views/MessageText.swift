import AppKit
import SwiftUI

/// A chat message in an AppKit text view: selectable, with clickable links and real tables.
/// SwiftUI's selectable `Text` re-lays out when clicked, shifting lines and dropping
/// selections. TextKit 1 because it draws `NSTextTable` blocks.
struct MessageText: NSViewRepresentable {
    let text: NSAttributedString
    /// Link color (the chat's tint).
    var linkColor: NSColor

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextView {
        let tv = FittingTextView(usingTextLayoutManager: false)
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = false
        tv.isVerticallyResizable = false
        tv.isHorizontallyResizable = false
        tv.delegate = context.coordinator
        tv.setContentHuggingPriority(.defaultLow, for: .horizontal)
        update(tv)
        return tv
    }

    func updateNSView(_ tv: NSTextView, context: Context) { update(tv) }

    private func update(_ tv: NSTextView) {
        if tv.textStorage?.isEqual(to: text) != true { tv.textStorage?.setAttributedString(text) }
        tv.linkTextAttributes = [.foregroundColor: linkColor, .cursor: NSCursor.pointingHand]
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView tv: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 400
        guard width.isFinite, width > 0, let container = tv.textContainer, let lm = tv.layoutManager else { return nil }
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(lm.usedRect(for: container).height))
    }

    /// Keeps the container as wide as the view so text lays out at its measured width, and
    /// drops the selection on focus loss so the transcript shows one selection at a time.
    final class FittingTextView: NSTextView {
        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { setSelectedRange(NSRange(location: selectedRange().location, length: 0)) }
            return resigned
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            if textContainer?.containerSize.width != newSize.width {
                textContainer?.containerSize = NSSize(width: newSize.width, height: .greatestFiniteMagnitude)
            }
        }
    }

    /// Opens clicked links through `LinkOpener`.
    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
            guard let url else { return false }
            LinkOpener.openNow(url)
            return true
        }
    }
}
