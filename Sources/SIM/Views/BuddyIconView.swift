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

/// A grid of every bundled icon.
struct BuddyIconPicker: View {
    let selected: String
    let pick: (String) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 4), count: 9), spacing: 4) {
                ForEach(BuddyIcons.catalog, id: \.self) { id in
                    Button { pick(id) } label: {
                        Group {
                            if let i = BuddyIcons.image(id) { Image(nsImage: i).resizable().padding(4) }
                        }
                        .frame(width: 40, height: 40)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(id == selected ? Color.accentColor.opacity(0.25) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .handCursor()
                    .help(id.replacingOccurrences(of: "_", with: " "))
                }
            }
            .padding(10)
        }
        .frame(width: 9 * 44 + 16, height: 320)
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
