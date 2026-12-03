import AppKit
import SwiftUI

/// A plain header with the app mark and a title, used at the top of the
/// Sign On and Buddy List windows.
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

/// An action icon loaded from the bundle resource `Icon-<name>`, falling
/// back to the SF Symbol `fallback` when the resource is missing (e.g. when
/// run outside the app bundle). Desaturated and dimmed when disabled.
/// Loaded images are cached per name on the main actor.
struct ActionIcon: View {
    let name: String
    let fallback: String
    var size: CGFloat = 30
    @Environment(\.isEnabled) private var enabled
    @MainActor private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let img = Self.image(name) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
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
        let i = NSImage(named: "Icon-\(n)")
        cache[n] = i
        return i
    }
}

/// The Buddy List's centered logo: the mascot beside the "SIM" wordmark and
/// the stacked full name, with an optional status line below.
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

/// The app mascot from the bundle resource `Mascot`, with an SF Symbol
/// fallback when the resource is missing.
struct MascotImage: View {
    let size: CGFloat
    @MainActor private static let image = NSImage(named: "Mascot")
    var body: some View {
        if let img = Self.image {
            Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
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

/// A vertical scroll view whose top and bottom edges fade into `fade` while
/// more content lies beyond them, so an unboxed list shows where it continues.
///
/// Overflow is tracked by comparing the content's frame, measured in the
/// scroll view's own coordinate space, with the scroll view's height. A nil
/// `fade` draws no fades.
struct FadingScrollView<Content: View>: View {
    var fade: Color?
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0
    @State private var more = ScrollOverflow()

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: ScrollOverflow.self) { [height] in
                let f = $0.frame(in: .named(fadingScrollSpace))
                return ScrollOverflow(above: f.minY < -1, below: f.maxY > height + 1)
            } action: { more = $0 }
        }
        .coordinateSpace(.named(fadingScrollSpace))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .overlay(alignment: .top) { edge(more.above, toward: .top) }
        .overlay(alignment: .bottom) { edge(more.below, toward: .bottom) }
        .animation(.easeOut(duration: 0.2), value: more)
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
