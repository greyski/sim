import AppKit
import SIMCore
import SwiftUI

/// App mark and title, shown at the top of Sign On and the Buddy List.
struct Banner: View {
    var title: String
    var subtitle: String? = nil
    var big = false
    var body: some View {
        HStack(spacing: 10) {
            MascotImage(size: big ? 64 : 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: big ? 26 : 15, weight: .heavy, design: .rounded))
                    .italic()
                    .foregroundStyle(Theme.brandText)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, big ? 22 : 9)
        .frame(maxWidth: .infinity)
    }
}

/// An action icon from the bundle resource `Icon-<name>`, or the SF Symbol `fallback`
/// when it's missing (e.g. outside the app bundle).
struct ActionIcon: View {
    let name: String
    let fallback: String
    var size: CGFloat = 30
    @Environment(\.isEnabled) private var enabled
    @MainActor private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let img = Self.image(name) {
                Image.art(img)
            } else {
                Image(systemName: fallback).resizable().scaledToFit().padding(size * 0.15)
            }
        }
        .frame(width: size, height: size)
        .saturation(enabled ? 1 : 0)
        .opacity(enabled ? 1 : 0.4)
    }

    @MainActor private static func image(_ n: String) -> NSImage? {
        if let i = cache[n] { return i }
        let i = RepoAssets.image(named: "Icon-\(n)", path: "icons/\(n).png")
        cache[n] = i
        return i
    }
}

/// The Buddy List logo: mascot, wordmark and full name, with an optional status line.
struct LogoBanner: View {
    var status: String? = nil
    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                MascotImage(size: 64)
                VStack(alignment: .leading, spacing: 0) {
                    Text("SIM")
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .italic()
                        .foregroundStyle(Theme.brandText)
                    Group {
                        Text("Slop Instant")
                        Text("Messenger")
                    }
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                }
            }
            if let status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }
}

/// The app mascot from the bundle, with an SF Symbol fallback.
struct MascotImage: View {
    let size: CGFloat
    @MainActor private static let image = RepoAssets.image(named: "Mascot", path: "mascot/banner.png")
    var body: some View {
        if let img = Self.image {
            Image.art(img).frame(width: size, height: size)
        } else {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: size * 0.7))
                .foregroundStyle(Theme.accent)
                .frame(width: size, height: size)
        }
    }
}

private let fadingScrollSpace = "FadingScrollView"

/// Which edges of a scroll view have content beyond them.
private struct ScrollOverflow: Equatable { var above = false, below = false }

/// A vertical scroll view whose edges fade into `fade` while more content lies beyond them.
/// A nil `fade` draws no fades; by default it fades into the window background.
struct FadingScrollView<Content: View>: View {
    var fade: Color? = Classic.shared.on ? nil : Theme.body
    /// Called when the content grows while scrolled to (or near) the bottom, so the
    /// caller can keep the newest rows in view (rows can finish sizing after a scroll).
    var onGrowAtBottom: (() -> Void)? = nil
    /// Kept true while the view is scrolled to (or near) the bottom.
    var atBottom: Binding<Bool>? = nil
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0
    @State private var frame: CGRect = .zero
    @State private var more = ScrollOverflow()
    @State private var follow = ScrollFollow()

    /// How far the content's end sits below the visible area.
    private var distance: CGFloat { frame.maxY - height }

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(fadingScrollSpace))
            } action: { f in
                let wasFollowing = follow.follows(distance: distance)
                let grew = f.height > frame.height + 0.5
                frame = f
                if !grew { follow.moved(to: distance) }
                update()
                if grew && wasFollowing { onGrowAtBottom?() }
            }
        }
        .coordinateSpace(.named(fadingScrollSpace))
        .background(ScrollUpWatcher { follow.readerScrolledUp(canMove: frame.minY < -0.5); update() })
        // The visible area changes too (the composer grows and shrinks), so the fades
        // are rechecked against it, not just when the content moves.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
            let wasFollowing = follow.follows(distance: distance)
            height = h
            update()
            if wasFollowing { onGrowAtBottom?() }
        }
        .overlay(alignment: .top) { edge(more.above, toward: .top) }
        .overlay(alignment: .bottom) { edge(more.below, toward: .bottom) }
        .animation(.easeOut(duration: 0.2), value: more)
    }

    private func update() {
        let m = ScrollOverflow(above: frame.minY < -1, below: frame.maxY > height + 1)
        if m != more { more = m }
        let bottom = follow.follows(distance: distance)
        if let atBottom, atBottom.wrappedValue != bottom { atBottom.wrappedValue = bottom }
    }

    /// A gradient that darkens toward `end`, shown only when `on`.
    @ViewBuilder private func edge(_ on: Bool, toward end: UnitPoint) -> some View {
        if let fade, on {
            LinearGradient(colors: [fade.opacity(0), fade],
                           startPoint: end == .top ? .bottom : .top, endPoint: end)
                .frame(height: 32)
                .allowsHitTesting(false)
        }
    }
}

/// Reports when the reader scrolls toward earlier content with the wheel or
/// trackpad over this view, including the glide after lifting off.
private struct ScrollUpWatcher: NSViewRepresentable {
    let onScrollUp: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.onScrollUp = onScrollUp }
    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var onScrollUp: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                if let self, event.window === self.window, event.scrollingDeltaY > 0,
                   self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
                    self.onScrollUp?()
                }
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

/// Art from the repo's assets folder, for tests run from the package, where the
/// app bundle's copies don't exist.
enum RepoAssets {
    static func image(_ path: String) -> NSImage? {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../assets/\(path)").standardized
        return NSImage(contentsOf: url)
    }

    /// The bundle image `name`, or the repo's copy at `path` when there's no bundle.
    static func image(named name: String, path: String) -> NSImage? {
        NSImage(named: name) ?? image(path)
    }
}

extension Image {
    /// Bundle art scaled smoothly to fit its frame.
    static func art(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
    }
}

/// A checkbox symbol, filled with `tint` when on.
struct Checkbox: View {
    let on: Bool
    let tint: Color

    var body: some View {
        Image(systemName: on ? "checkmark.square.fill" : "square")
            .foregroundStyle(on ? tint : .secondary)
    }
}

/// Lays children out left to right, wrapping onto a new row when one fills up.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let gap = rows[rows.count - 1].items.isEmpty ? 0 : spacing
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + gap + size.width > width {
                rows.append(Row())
            }
            let r = rows.count - 1
            rows[r].width += (rows[r].items.isEmpty ? 0 : spacing) + size.width
            rows[r].height = max(rows[r].height, size.height)
            rows[r].items.append(i)
        }
        return rows.filter { !$0.items.isEmpty }
    }
}

extension NSPasteboard {
    /// Replaces the contents with plain text.
    func copy(_ text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}

/// Runs `action` for a Command-key shortcut pressed while this view's window is key,
/// ahead of the menu bar and text views, which may claim the same keys.
struct ShortcutWatcher: NSViewRepresentable {
    let key: String
    var shift = false
    let action: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) {
        view.key = key
        view.shift = shift
        view.action = action
    }
    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var key = ""
        var shift = false
        var action: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === self.window,
                      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == (self.shift ? [.command, .shift] : [.command]),
                      event.charactersIgnoringModifiers?.lowercased() == self.key else { return event }
                self.action?()
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
