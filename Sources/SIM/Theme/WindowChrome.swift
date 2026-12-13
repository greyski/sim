import AppKit
import SwiftUI

/// The kind of window `WindowChrome` styles; each has its own non-Classic look.
enum WindowKind { case buddyList(Tint), im(Tint), utility }

/// Styles a window's title bar for its `WindowKind` and the current mode.
/// Re-applies on every SwiftUI update so toggling Classic Mode restyles open windows.
struct WindowChrome: NSViewRepresentable {
    let kind: WindowKind
    let classic: Bool
    var onWindow: (NSWindow) -> Void = { _ in }

    func makeNSView(context: Context) -> Probe { Probe { [self] w in apply(w); onWindow(w) } }

    func updateNSView(_ v: Probe, context: Context) {
        v.onWindow = { [self] w in apply(w); onWindow(w) }
        if let w = v.window { apply(w) }
    }

    /// Reports the window on join and again a run-loop turn later: AppKit rebuilds the
    /// title bar after a style-mask change and can drop settings made alongside it.
    final class Probe: NSView {
        var onWindow: (NSWindow) -> Void
        init(onWindow: @escaping (NSWindow) -> Void) {
            self.onWindow = onWindow
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window else { return }
            onWindow(w)
            Task { @MainActor [weak self] in self?.onWindow(w) }
        }
    }

    private func apply(_ w: NSWindow) {
        if classic {
            if w.styleMask.contains(.fullSizeContentView) { w.styleMask.remove(.fullSizeContentView) }
            // Must follow the style-mask change, which rebuilds the title bar.
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.backgroundColor = NSColor(Classic.xpBlue)
            w.appearance = NSAppearance(named: .aqua)
            w.contentView?.appearance = nil
            ClassicBar.install(in: w)
            return
        }
        defer { w.titlebarAppearsTransparent = true }
        ClassicBar.remove(from: w)
        w.appearance = nil
        w.contentView?.appearance = nil
        switch kind {
        case .buddyList(let tint):
            w.styleMask.insert(.fullSizeContentView)
            w.titleVisibility = .visible
            w.backgroundColor = tint.platformBody
        case .utility:
            w.styleMask.insert(.fullSizeContentView)
            w.titleVisibility = .hidden
            w.backgroundColor = .windowBackgroundColor
        case .im(let tint):
            w.styleMask.remove(.fullSizeContentView)
            w.titleVisibility = .visible
            w.backgroundColor = tint.platformBody
        }
    }
}

extension View {
    /// The usual window setup: background and tint, plus `WindowChrome` for `kind`.
    /// A tinted kind colors the window with its tint outside Classic Mode.
    /// `filled: false` leaves the window's own background showing, as behind a banner.
    func simWindow(_ kind: WindowKind, filled: Bool = true,
                   onWindow: @escaping (NSWindow) -> Void = { _ in }) -> some View {
        let tint: Tint? = switch kind {
        case .buddyList(let t), .im(let t): Classic.shared.on ? nil : t
        case .utility: nil
        }
        return background(filled ? (tint?.body ?? Theme.body) : .clear)
            .tint(tint?.color ?? Theme.select)
            .background(WindowChrome(kind: kind, classic: Classic.shared.on, onWindow: onWindow))
    }
}

/// Classic Mode's title bar: a solid blue layer inside AppKit's title-bar view.
/// Re-hides AppKit's title label on every layout because SwiftUI can re-enable it.
final class ClassicBar: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Solid white whether or not the window is key.
    private let label: NSTextField = {
        let l = NSTextField(labelWithString: "")
        l.font = .boldSystemFont(ofSize: 13)
        l.textColor = .white
        l.lineBreakMode = .byTruncatingTail
        return l
    }()
    private var titleWatch: NSKeyValueObservation?
    private var focusWatch: [NSObjectProtocol] = []

    /// AppKit redraws the title bar, and shows its own title again, when key status changes.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusWatch.forEach(NotificationCenter.default.removeObserver)
        focusWatch = []
        guard let w = window else { return }
        focusWatch = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.hideSystemTitle(true)
                    self?.needsLayout = true
                    Task { @MainActor in self?.hideSystemTitle(true) }
                }
            }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Starts after the traffic lights, vertically centered like AppKit's title.
    fileprivate func layoutLabel(_ w: NSWindow) {
        label.stringValue = w.title
        label.sizeToFit()
        let x = (w.standardWindowButton(.zoomButton)?.frame.maxX ?? 70) + 14
        let h = label.frame.height
        label.frame = NSRect(x: x, y: ((bounds.height - h) / 2).rounded(),
                             width: max(0, min(label.frame.width, bounds.width - x - 8)), height: h)
    }
    override func layout() {
        super.layout()
        if let w = window { layoutLabel(w) }
        hideSystemTitle(true)
    }

    /// Shows or hides AppKit's own title label, a sibling in the title bar.
    fileprivate func hideSystemTitle(_ hide: Bool) {
        for case let t as NSTextField in superview?.subviews ?? [] where t.isHidden != hide {
            t.isHidden = hide
        }
    }

    @MainActor static func install(in w: NSWindow) {
        guard let bar = w.standardWindowButton(.closeButton)?.superview else { return }
        let v = bar.subviews.lazy.compactMap { $0 as? ClassicBar }.first ?? {
            let v = ClassicBar(frame: bar.bounds)
            v.wantsLayer = true
            v.autoresizingMask = [.width, .height]
            return v
        }()
        v.layer?.backgroundColor = NSColor(Classic.xpBlue).cgColor
        v.frame = bar.bounds
        v.layoutLabel(w)
        v.hideSystemTitle(true)
        if v.titleWatch == nil {
            v.titleWatch = w.observe(\.title) { [weak v] w, _ in
                Task { @MainActor in v?.layoutLabel(w) }
            }
        }
        // Above any material AppKit draws, below the title and buttons.
        let material = bar.subviews.last { $0 is NSVisualEffectView }
        if v.superview == nil || material.map({ bar.subviews.firstIndex(of: $0)! > bar.subviews.firstIndex(of: v)! }) == true {
            v.removeFromSuperview()
            bar.addSubview(v, positioned: material == nil ? .below : .above, relativeTo: material)
        }
    }

    @MainActor static func remove(from w: NSWindow) {
        w.standardWindowButton(.closeButton)?.superview?.subviews
            .compactMap { $0 as? ClassicBar }.forEach { $0.hideSystemTitle(false); $0.removeFromSuperview() }
    }
}
