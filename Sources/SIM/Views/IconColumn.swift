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

/// The modern layout's band across the top of an IM window: the buddy's icon
/// over its wallpaper, what it's doing in a bubble beside it, and its model.
struct BuddyHeader: View {
    let chat: Chat

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            BuddyIconView(id: BuddyIcons.icon(for: chat.sessionId),
                          help: "Click to change \(chat.screenName)'s model, icon, color and background.",
                          chat: chat)
            SideBubble(chat: chat)
                .frame(maxWidth: .infinity, alignment: .leading)
            ModelTag(chat: chat)
                .padding(.leading, 6)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background {
            TurnWallpaper(motif: BuddyIcons.wall(for: chat.sessionId), hue: chat.tint.hue, turn: chat, mine: false)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(chat.tint.border).frame(height: 0.5) }
    }
}

/// The agent's latest step as a speech bubble aimed left at the icon. It pops
/// in, swaps as the work moves on, and pops away when the reply arrives.
private struct SideBubble: View {
    let chat: Chat

    var body: some View {
        ZStack(alignment: .leading) {
            if let text = chat.doing {
                HStack(spacing: -1) {
                    Color.clear.frame(width: 7, height: 12)
                    Text(text)
                        .id(text)
                        .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity),
                                                removal: .opacity))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                }
                // Tail and body flattened first, so the see-through fill has no seam.
                .background {
                    HStack(spacing: -1) {
                        BubbleTail()
                            .fill(Theme.tile)
                            .frame(width: 12, height: 7)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 7, height: 12)
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.tile)
                    }
                    .compositingGroup()
                    .opacity(Classic.shared.on ? 1 : Theme.seeThrough)
                }
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                .help(text)
                .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: chat.doing)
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
                  moving: mine || turn?.busy == true, pace: mine ? Pace.normal : turn?.motionPace ?? Pace.normal)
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

/// The chat's agent mark over the model it runs, pinned under the wallpaper; click to change it.
private struct ModelTag: View {
    let chat: Chat

    var body: some View {
        let classic = Classic.shared.on
        Menu {
            ModelPicker(chat: chat).pickerStyle(.inline)
        } label: {
            VStack(spacing: 2) {
                if !classic { Silhouette(icon: chat.agent.icon, color: Theme.ink, size: 16) }
                Text(chat.modelLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, classic ? 3 : 4)
            .classicBox(fill: Theme.tile.opacity(classic ? 0.9 : Theme.seeThrough), radius: 8)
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
