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

    var body: some View {
        VStack(spacing: 8) {
            TextField("Search icons", text: $query)
                .textFieldStyle(.roundedBorder)
            if query.isEmpty {
                HStack(spacing: 2) {
                    ForEach(IconCatalog.groups, id: \.self) { g in
                        Button { group = g } label: {
                            Image(systemName: IconCatalog.symbol(forGroup: g))
                                .frame(width: 30, height: 24)
                                .pickedHighlight(g == group)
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
                            .pickedHighlight(e.id == selected)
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
