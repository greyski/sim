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
            if let chat { ChatModelTag(chat: chat).padding(.bottom, 6) }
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
            SpeechBubble(chat.doing, ink: Theme.ink, fill: Theme.tile)
                .help(chat.doing ?? "")
                .frame(maxWidth: .infinity, alignment: .leading)
            ChatModelTag(chat: chat)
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

/// The chat's model tag; click to change the model.
private struct ChatModelTag: View {
    let chat: Chat

    var body: some View {
        let classic = Classic.shared.on
        ModelTag(model: chat.modelLabel, mark: chat.agent.icon, showsMark: !classic, ink: Theme.ink,
                 fill: classic ? Classic.white : Theme.tile.opacity(Theme.seeThrough),
                 border: classic ? Classic.boxBorder : nil) {
            ModelPicker(chat: chat).pickerStyle(.inline)
        }
        .handCursor()
        .help("The model \(chat.screenName) is using. Click to change it.")
    }
}
