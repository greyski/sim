import SwiftUI

/// Buddy List groups as both apps show them.
public enum BuddyGroups {
    /// The catch-all group: it can't be renamed or deleted, and it's hidden while empty.
    public static let fallback = "Buddies"

    public static func isShown(_ name: String, members: Int) -> Bool {
        name != fallback || members > 0
    }
}

/// An open Merge Chats sheet or window, with the chats ticked when it opened.
public struct MergeRequest: Identifiable, Sendable {
    public let id = UUID()
    public let preselected: [String]

    public init(preselected: [String]) { self.preselected = preselected }
}

/// A collapsible group header's label: a disclosure arrow and "Name (online/total)".
public struct GroupHeaderLabel: View {
    let name: String
    let online: Int
    let total: Int
    let open: Bool
    let accent: Color
    let ink: Color
    let font: Font

    public init(name: String, online: Int, total: Int, open: Bool, accent: Color, ink: Color = Design.ink,
                font: Font = .system(size: 13, weight: .bold)) {
        self.name = name
        self.online = online
        self.total = total
        self.open = open
        self.accent = accent
        self.ink = ink
        self.font = font
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: open ? "arrowtriangle.down.fill" : "arrowtriangle.right.fill")
                .font(.system(size: 8))
                .foregroundStyle(accent)
            Text("\(name) (\(online)/\(total))")
                .font(font)
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
    }
}

/// A buddy row's label: a presence figure, an optional icon, and the screen name, which
/// has a band of `color` sweeping across it while the buddy works. `badge` follows the name.
public struct BuddyRowLabel<Icon: View, Badge: View>: View {
    let name: String
    let color: Color
    let online: Bool
    let lit: Bool
    let busy: Bool
    let pace: Double
    let font: Font
    let markSize: CGFloat
    let markHelp: String
    let invited: Bool
    let icon: Icon
    let badge: Badge

    /// `online` sets the name's weight; `lit` colors the presence figure (by default, when online).
    public init(name: String, color: Color, online: Bool, lit: Bool? = nil, busy: Bool, pace: Double = Pace.normal,
                font: Font = .system(size: 13), markSize: CGFloat = 14, markHelp: String = "",
                invited: Bool = false, @ViewBuilder icon: () -> Icon, @ViewBuilder badge: () -> Badge) {
        self.invited = invited
        self.name = name
        self.color = color
        self.online = online
        self.lit = lit ?? online
        self.busy = busy
        self.pace = pace
        self.font = font
        self.markSize = markSize
        self.markHelp = markHelp
        self.icon = icon()
        self.badge = badge()
    }

    public var body: some View {
        HStack(spacing: 6) {
            Silhouette(icon: IconCatalog.rowMark(invited: invited), color: lit ? color : Color.gray.opacity(0.5), size: markSize)
                .help(markHelp)
            icon
            MarqueeText(text: name, color: color, active: busy, pace: pace)
                .font(font)
                .fontWeight(online ? .semibold : .regular)
                .foregroundStyle(online ? Color.primary : Color.secondary)
                .lineLimit(1)
            badge
            Spacer(minLength: 0)
        }
    }
}

extension BuddyRowLabel where Icon == EmptyView, Badge == EmptyView {
    public init(name: String, color: Color, online: Bool, lit: Bool? = nil, busy: Bool, pace: Double = Pace.normal,
                font: Font = .system(size: 13), markSize: CGFloat = 14, markHelp: String = "", invited: Bool = false) {
        self.init(name: name, color: color, online: online, lit: lit, busy: busy, pace: pace, font: font,
                  markSize: markSize, markHelp: markHelp, invited: invited, icon: { EmptyView() }, badge: { EmptyView() })
    }
}
