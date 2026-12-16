import SwiftUI

/// A buddy icon in its frame. Clicking it runs `tap`, or opens the buddy's
/// style panel when it belongs to a chat.
struct BuddyIconView: View {
    let id: String
    let help: String
    var tap: (() -> Void)?
    var chat: Chat?
    @State private var picking = false

    static let size: CGFloat = 64

    var body: some View {
        Button { if chat != nil { picking = true } else { tap?() } } label: {
            Group {
                if let i = IconCatalog.image(id) {
                    Image(nsImage: i).resizable().interpolation(.high).padding(6)
                } else {
                    Color.clear
                }
            }
            .frame(width: Self.size, height: Self.size)
            // Only Classic Mode frames the icon; otherwise it sits right on the wallpaper.
            .classicBox()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .help(help)
        .popover(isPresented: $picking, arrowEdge: .trailing) {
            if let chat { BuddyStyleView(chat: chat) }
        }
    }
}

/// Every bundled icon, by category, with search.
struct BuddyIconPicker: View {
    let selected: String
    let pick: (String) -> Void
    @State private var group = IconCatalog.groups.first ?? ""
    @State private var query = ""

    private static let columns = 9
    /// A symbol per emoji category.
    private static let symbols: [String: String] = [
        "Smileys & Emotion": "face.smiling", "People & Body": "hand.wave", "Animals & Nature": "pawprint",
        "Food & Drink": "fork.knife", "Travel & Places": "car", "Activities": "soccerball",
        "Objects": "lightbulb", "Symbols": "heart",
    ]

    var body: some View {
        VStack(spacing: 8) {
            TextField("Search icons", text: $query)
                .textFieldStyle(.roundedBorder)
            if query.isEmpty {
                HStack(spacing: 2) {
                    ForEach(IconCatalog.groups, id: \.self) { g in
                        Button { group = g } label: {
                            Image(systemName: Self.symbols[g] ?? "square.grid.2x2")
                                .frame(width: 30, height: 24)
                                .pickedBackground(g == group)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .help(g)
                    }
                }
            }
            let items = IconCatalog.filter(group: group, query: query)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 4), count: Self.columns), spacing: 4) {
                    ForEach(items, id: \.id) { e in
                        Button { pick(e.id) } label: {
                            Group {
                                if let i = IconCatalog.image(e.id) { Image(nsImage: i).resizable().padding(4) }
                            }
                            .frame(width: 40, height: 40)
                            .pickedBackground(e.id == selected)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .help(e.name)
                    }
                }
                if items.isEmpty {
                    Text("No icons match.").foregroundStyle(.secondary).padding(.top, 40)
                }
            }
            .frame(height: 300)
            .id(group + "|" + query)   // a new category or search starts at the top
        }
        .padding(10)
        .frame(width: CGFloat(Self.columns) * 44 + 16)
        .onDisappear { query = "" }   // a search lasts only while the picker is open
    }
}

private extension View {
    /// The highlight behind the chosen tab or icon in the picker.
    func pickedBackground(_ on: Bool) -> some View {
        background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor.opacity(0.25) : .clear))
    }
}

extension View {
    /// The pointing-hand cursor on hover while enabled (macOS 14 has no `pointerStyle`).
    /// Apply it before `.disabled` so it sees the control's state.
    func handCursor() -> some View { modifier(HandCursor()) }
}

private struct HandCursor: ViewModifier {
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        content.onContinuousHover { phase in
            if case .active = phase, enabled { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
    }
}
