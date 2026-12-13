import SwiftUI

/// The column at the side of an IM window: a wallpaper with a buddy icon at the top.
struct IconColumn: View {
    let icon: String
    let motif: String
    let hue: Double
    let help: String
    var tap: (() -> Void)?
    /// Wider than the icon, so the status bubble has room.
    static let width: CGFloat = 100
    /// A buddy's chat: shows what its agent is doing in a bubble under the icon,
    /// and clicking the icon opens the buddy's style panel.
    var chat: Chat?
    /// The chat whose work makes this column drift. Your own column (`mine`) always drifts.
    var turn: Chat?
    var mine = false

    var body: some View {
        ZStack(alignment: .top) {
            TurnWallpaper(motif: motif, hue: hue, turn: turn, mine: mine)
            VStack(spacing: 0) {
                BuddyIconView(id: icon, help: help, tap: tap, chat: chat).padding(6)
                if let chat { DoingBubble(chat: chat) }
            }
        }
        .overlay(alignment: .bottom) {
            if let chat { ModelTag(chat: chat).padding(.bottom, 6) }
        }
        .frame(width: IconColumn.width)
        .frame(maxHeight: .infinity)
        .classicBox(radius: 10)
    }
}

/// The buddy's wallpaper drifts while it works; yours always drifts, since you can type any time.
/// Reads `busy` on its own, so a turn change doesn't redraw the rest of the column.
private struct TurnWallpaper: View {
    let motif: String
    let hue: Double
    let turn: Chat?
    let mine: Bool

    var body: some View {
        Wallpaper(motif: motif, hue: hue, light: Classic.shared.on,
                  moving: mine || turn?.busy == true)
    }
}

/// A speech bubble with the agent's latest step, like a status update. It pops
/// in, swaps as the work moves on, and pops away when the reply arrives.
private struct DoingBubble: View {
    let chat: Chat

    var body: some View {
        let classic = Classic.shared.on
        ZStack(alignment: .top) {
            if let text = chat.doing {
                // Classic Mode outlines the tail and lays it over the box's top edge,
                // so the border runs around the tail instead of under it.
                VStack(spacing: classic ? -1 : 0) {
                    BubbleTail()
                        .fill(classic ? Classic.white : Theme.tile)
                        .overlay { if classic { BubbleTail(closed: false).stroke(Classic.boxBorder, lineWidth: 1) } }
                        .frame(width: 12, height: 6)
                        .zIndex(1)
                    Text(text)
                        .id(text)
                        .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity),
                                                removal: .opacity))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(5)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity)
                        .classicBox(fill: Theme.tile, radius: 7)
                }
                .shadow(color: .black.opacity(classic ? 0 : 0.18), radius: 2, y: 1)
                .padding(.horizontal, 6)
                .help(text)
                .transition(.scale(scale: 0.6, anchor: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: chat.doing)
    }
}

/// The model this chat runs, pinned under the wallpaper; click to change it.
private struct ModelTag: View {
    let chat: Chat

    var body: some View {
        let classic = Classic.shared.on
        Menu {
            ModelPicker(chat: chat).pickerStyle(.inline)
        } label: {
            Text(chat.modelLabel)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .classicBox(fill: Theme.tile.opacity(0.9), radius: 8)
                .shadow(color: .black.opacity(classic ? 0 : 0.15), radius: 1.5, y: 1)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .handCursor()
        .help("The model \(chat.screenName) is using. Click to change it.")
    }
}

/// The little point on top of the bubble, aimed at the icon.
private struct BubbleTail: Shape {
    /// Open leaves out the base, for outlining just the two sides.
    var closed = true

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        if closed { p.closeSubpath() }
        return p
    }
}
