import SwiftUI
import UIKit

/// The composer's text box: grows to `maxLines`, then scrolls. Unlike a SwiftUI
/// text field it takes pasted pictures, handing them to `pasteImages`.
struct ComposerField: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    @Binding var focused: Bool
    var minLines = 1
    var maxLines = 6
    /// Nil when pictures can't be attached; pasting one then does nothing.
    var pasteImages: (([UIImage]) -> Void)?

    func makeUIView(context: Context) -> PastingTextView {
        let v = PastingTextView()
        v.delegate = context.coordinator
        v.font = .preferredFont(forTextStyle: .body)
        v.adjustsFontForContentSizeCategory = true
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.isScrollEnabled = false
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.placeholder.font = v.font
        v.placeholder.adjustsFontForContentSizeCategory = true
        v.placeholder.textColor = .placeholderText
        return v
    }

    func updateUIView(_ v: PastingTextView, context: Context) {
        context.coordinator.parent = self
        if v.text != text { v.text = text }
        v.placeholder.text = placeholder
        v.placeholder.isHidden = !text.isEmpty
        v.pasteImages = pasteImages
        // After the current update, so SwiftUI isn't changed mid-update by the delegate.
        if focused != v.isFirstResponder {
            DispatchQueue.main.async {
                if focused, v.window != nil { v.becomeFirstResponder() } else if !focused { v.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: PastingTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 200
        let line = v.font?.lineHeight ?? 20
        let fit = Self.height(of: v.attributedText, font: v.font, width: width)
        let height = min(max(fit, line * CGFloat(minLines)), line * CGFloat(maxLines))
        let scrolls = fit > height + 0.5
        if v.isScrollEnabled != scrolls {
            DispatchQueue.main.async {
                v.isScrollEnabled = scrolls
                if scrolls { v.scrollRangeToVisible(v.selectedRange) }
            }
        }
        return CGSize(width: width, height: ceil(height))
    }

    /// Measured on a copy that never scrolls: a scrolling text view measures
    /// differently, which would flip scrolling on and off as the text is typed.
    private static let measurer: UITextView = {
        let t = UITextView()
        t.isScrollEnabled = false
        t.textContainerInset = .zero
        t.textContainer.lineFragmentPadding = 0
        return t
    }()

    private static func height(of text: NSAttributedString?, font: UIFont?, width: CGFloat) -> CGFloat {
        measurer.font = font
        measurer.attributedText = text
        return measurer.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ComposerField
        init(_ parent: ComposerField) { self.parent = parent }

        func textViewDidChange(_ v: UITextView) {
            parent.text = v.text
            (v as? PastingTextView)?.placeholder.isHidden = !v.text.isEmpty
        }
        func textViewDidBeginEditing(_ v: UITextView) { if !parent.focused { parent.focused = true } }
        func textViewDidEndEditing(_ v: UITextView) { if parent.focused { parent.focused = false } }
    }
}

/// A text view whose Paste also takes pictures.
final class PastingTextView: UITextView {
    let placeholder = UILabel()
    var pasteImages: (([UIImage]) -> Void)?

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.leadingAnchor.constraint(equalTo: leadingAnchor),
            placeholder.topAnchor.constraint(equalTo: topAnchor),
            placeholder.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var pastesPictures: Bool { pasteImages != nil && UIPasteboard.general.hasImages }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), pastesPictures { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        guard pastesPictures, let images = UIPasteboard.general.images, !images.isEmpty else { return super.paste(sender) }
        pasteImages?(images)
        // Text copied along with the picture still goes in the box.
        if UIPasteboard.general.hasStrings { super.paste(sender) }
    }
}
