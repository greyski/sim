import SwiftUI

/// The column at the side of an IM window: a wallpaper with a buddy icon at the top.
struct IconColumn: View {
    let icon: String
    let motif: String
    let hue: Double
    let help: String
    var sessionId: String?
    var tap: (() -> Void)?
    /// Wider than the icon, so the status bubble has room.
    static let width: CGFloat = 100
    /// Shows what this chat's agent is doing in a bubble under the icon.
    var chat: Chat?
    /// The chat whose turn this column shows: the wallpaper drifts while it's
    /// this side's turn (the agent's while it works, yours while it waits).
    var turn: Chat?
    var mine = false

    var body: some View {
        let classic = Classic.shared.on
        ZStack(alignment: .top) {
            TurnWallpaper(motif: motif, hue: hue, turn: turn, mine: mine)
            VStack(spacing: 0) {
                BuddyIconView(id: icon, help: help, sessionId: sessionId, tap: tap).padding(6)
                if let chat { DoingBubble(chat: chat) }
            }
        }
        .frame(width: IconColumn.width)
        .frame(maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: classic ? 0 : 10))
        .overlay {
            if classic { Rectangle().strokeBorder(Classic.boxBorder, lineWidth: 1) }
        }
    }
}

/// Reads `busy` on its own, so a turn change doesn't redraw the rest of the column.
private struct TurnWallpaper: View {
    let motif: String
    let hue: Double
    let turn: Chat?
    let mine: Bool

    var body: some View {
        Wallpaper(motif: motif, hue: hue, light: Classic.shared.on,
                  moving: turn.map { $0.busy != mine } ?? false)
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
                VStack(spacing: 0) {
                    BubbleTail()
                        .fill(classic ? Classic.white : Color(nsColor: .textBackgroundColor))
                        .frame(width: 12, height: 6)
                    Text(text)
                        .id(text)
                        .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity),
                                                removal: .opacity))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(classic ? Color.black : Color.primary)
                        .multilineTextAlignment(.center)
                        .lineLimit(5)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity)
                        .background(classic ? Classic.white : Color(nsColor: .textBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: classic ? 0 : 7))
                        .overlay {
                            if classic { Rectangle().strokeBorder(Classic.boxBorder, lineWidth: 1) }
                        }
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

/// The little point on top of the bubble, aimed at the icon.
private struct BubbleTail: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
