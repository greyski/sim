import SwiftUI

/// My Profile: the one place to set your buddy icon and its wallpaper.
struct ProfileView: View {
    @State private var tab = 0
    private var book: BuddyIconBook { BuddyIconBook.shared }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            IconColumn(icon: book.mine, motif: book.wallMotif, hue: WallColors.hue(book.wallColor),
                       help: "Your buddy icon")
                .frame(height: 220)
            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: $tab) {
                    Text("Buddy Icon").tag(0)
                    Text("Background").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if tab == 0 {
                    BuddyIconPicker(selected: book.mine) { book.mine = $0 }
                } else {
                    HStack(spacing: 8) {
                        ForEach(WallColors.all, id: \.name) { c in
                            Button { book.wallColor = c.name } label: {
                                Wallpaper(motif: "", hue: c.hue)
                                    .frame(width: 26, height: 26)
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(c.name == book.wallColor ? Color.accentColor : .secondary.opacity(0.4),
                                                                   lineWidth: c.name == book.wallColor ? 3 : 1))
                            }
                            .buttonStyle(.plain)
                            .handCursor()
                            .help(c.name.capitalized)
                        }
                        Spacer()
                        Button("Plain") { book.wallMotif = "" }
                            .disabled(book.wallMotif.isEmpty)
                    }
                    Text("Pick a pattern to tile behind your icon.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    BuddyIconPicker(selected: book.wallMotif) { book.wallMotif = $0 }
                }
            }
        }
        .padding(16)
        .frame(width: 9 * 44 + 16 + BuddyIconView.size + 12 + 48)
        .fixedSize(horizontal: false, vertical: true)
    }
}
