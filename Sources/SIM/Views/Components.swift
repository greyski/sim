import AppKit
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
        let i = NSImage(named: "Icon-\(n)") ?? RepoAssets.image("icons/\(n).png")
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
    @MainActor private static let image = NSImage(named: "Mascot") ?? RepoAssets.image("mascot/banner.png")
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

/// A vertical scroll view whose edges fade into `fade` while more content lies beyond them.
/// A nil `fade` draws no fades.
struct FadingScrollView<Content: View>: View {
    var fade: Color?
    /// Called when the content grows while scrolled to the bottom, so the caller
    /// can keep the newest rows in view (rows can finish sizing after a scroll).
    var onGrowAtBottom: (() -> Void)? = nil
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0
    @State private var more = ScrollOverflow()
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(fadingScrollSpace))
            } action: { f in
                let wasAtBottom = !more.below
                let grew = f.height > contentHeight + 0.5
                contentHeight = f.height
                more = ScrollOverflow(above: f.minY < -1, below: f.maxY > height + 1)
                if grew && wasAtBottom { onGrowAtBottom?() }
            }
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

/// Art from the repo's assets folder, for tests run from the package, where the
/// app bundle's copies don't exist.
enum RepoAssets {
    static func image(_ path: String) -> NSImage? {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../assets/\(path)").standardized
        return NSImage(contentsOf: url)
    }
}
