import SwiftUI

/// The agent's latest step as a speech bubble aimed left at the icon beside it. It pops
/// in, swaps as the work moves on, and pops away when `text` goes nil.
public struct SpeechBubble: View {
    let text: String?
    let font: Font
    let ink: Color
    let fill: Color

    public init(_ text: String?, font: Font = .system(size: 12, weight: .medium),
                ink: Color = Design.ink, fill: Color = Design.band) {
        self.text = text
        self.font = font
        self.ink = ink
        self.fill = fill
    }

    public var body: some View {
        ZStack(alignment: .leading) {
            if let text {
                HStack(spacing: -1) {
                    Color.clear.frame(width: 7, height: 12)
                    Text(text)
                        .id(text)
                        .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity),
                                                removal: .opacity))
                        .font(font)
                        .foregroundStyle(ink)
                        .lineLimit(2)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                }
                // Tail and body flattened first, so the see-through fill has no seam.
                .background {
                    HStack(spacing: -1) {
                        BubbleTail()
                            .fill(fill)
                            .frame(width: 12, height: 7)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 7, height: 12)
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(fill)
                    }
                    .compositingGroup()
                    .opacity(Design.seeThrough)
                }
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: text)
    }
}

/// The chat's agent mark over the model it runs, on a tile over the wallpaper; opens
/// `items` (usually a model picker) as a menu.
public struct ModelTag<Items: View>: View {
    let model: String
    let mark: String?
    let showsMark: Bool
    let ink: Color
    let fill: Color
    let border: Color?
    let font: Font
    let chevron: Bool
    let items: Items

    /// `mark` is the agent's icon (nil draws a person). With a `border` the tile is a square,
    /// framed box without a shadow. `chevron` adds an up-down arrow for screens without hover help.
    public init(model: String, mark: String?, showsMark: Bool = true, ink: Color = Design.ink,
                fill: Color = Design.band.opacity(Design.seeThrough), border: Color? = nil,
                font: Font = .system(size: 10, weight: .semibold), chevron: Bool = false,
                @ViewBuilder items: () -> Items) {
        self.model = model
        self.mark = mark
        self.showsMark = showsMark
        self.ink = ink
        self.fill = fill
        self.border = border
        self.font = font
        self.chevron = chevron
        self.items = items()
    }

    public var body: some View {
        Menu { items } label: {
            VStack(spacing: 2) {
                if showsMark { AgentMark(icon: mark, color: ink, size: 16) }
                HStack(spacing: 3) {
                    Text(model)
                    if chevron { Image(systemName: "chevron.up.chevron.down").imageScale(.small) }
                }
                .font(font)
                .foregroundStyle(ink)
                .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, border == nil ? 4 : 3)
            .modifier(Tile(fill: fill, border: border))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private struct Tile: ViewModifier {
        let fill: Color
        let border: Color?

        func body(content: Content) -> some View {
            if let border {
                content
                    .background(fill, in: Rectangle())
                    .overlay(Rectangle().strokeBorder(border, lineWidth: 1))
            } else {
                content
                    .background(fill, in: RoundedRectangle(cornerRadius: 8))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
            }
        }
    }
}

/// The chat's agent as a one-color icon; a person when the agent isn't known.
public struct AgentMark: View {
    let icon: String?
    let color: Color
    let size: CGFloat

    public init(icon: String?, color: Color, size: CGFloat = 16) {
        self.icon = icon
        self.color = color
        self.size = size
    }

    public var body: some View {
        if let icon {
            Silhouette(icon: icon, color: color, size: size)
        } else {
            Image(systemName: "person.fill")
                .font(.system(size: size - 3))
                .foregroundStyle(color)
                .frame(width: size, height: size)
        }
    }
}
