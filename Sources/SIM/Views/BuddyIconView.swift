import SwiftUI

/// A buddy icon in its frame. Clicking it runs `tap`, or opens the picker when `choose` is set.
struct BuddyIconView: View {
    let id: String
    let help: String
    var choose: ((String) -> Void)?
    var tap: (() -> Void)?
    @State private var picking = false

    static let size: CGFloat = 64

    var body: some View {
        let classic = Classic.shared.on
        Button { if choose != nil { picking = true } else { tap?() } } label: {
            Group {
                if let i = BuddyIcons.image(id) {
                    Image(nsImage: i).resizable().interpolation(.high).padding(6)
                } else {
                    Color.clear
                }
            }
            .frame(width: Self.size, height: Self.size)
            .background(classic ? Classic.white : Color(nsColor: .windowBackgroundColor).opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: classic ? 0 : 10))
            .overlay {
                if classic { Rectangle().strokeBorder(Classic.boxBorder, lineWidth: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .help(help)
        .popover(isPresented: $picking, arrowEdge: .trailing) {
            BuddyIconPicker(selected: id) { new in
                picking = false
                choose?(new)
            }
        }
    }
}

/// Every bundled icon, by category, with search.
struct BuddyIconPicker: View {
    let selected: String
    let pick: (String) -> Void
    @State private var group = BuddyIcons.groups.first ?? ""
    @State private var query = ""

    private static let columns = 9
    /// A symbol per emoji category, in catalog order.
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
                    ForEach(BuddyIcons.groups, id: \.self) { g in
                        Button { group = g } label: {
                            Image(systemName: Self.symbols[g] ?? "square.grid.2x2")
                                .frame(width: 30, height: 24)
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(g == group ? Color.accentColor.opacity(0.25) : .clear))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .help(g)
                    }
                }
            }
            let items = BuddyIcons.filter(group: group, query: query)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 4), count: Self.columns), spacing: 4) {
                    ForEach(items, id: \.id) { e in
                        Button { pick(e.id) } label: {
                            Group {
                                if let i = BuddyIcons.image(e.id) { Image(nsImage: i).resizable().padding(4) }
                            }
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(e.id == selected ? Color.accentColor.opacity(0.25) : .clear))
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
        }
        .padding(10)
        .frame(width: CGFloat(Self.columns) * 44 + 16)
    }
}

extension View {
    /// The pointing-hand cursor on hover (macOS 14 has no `pointerStyle`).
    func handCursor() -> some View {
        onContinuousHover { phase in
            if case .active = phase { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
    }
}
