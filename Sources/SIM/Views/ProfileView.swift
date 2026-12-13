import SwiftUI

/// My Profile: the one place to set your buddy icon and its wallpaper.
struct ProfileView: View {
    private var book: BuddyIconBook { BuddyIconBook.shared }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            IconColumn(icon: book.mine, motif: book.wallMotif, hue: WallColors.hue(book.wallColor),
                       help: "Your buddy icon")
                .frame(height: 220)
            StyleEditor(icon: book.mine, setIcon: { book.mine = $0 },
                        motif: book.wallMotif, setMotif: { book.wallMotif = $0 },
                        colors: WallColors.all, color: book.wallColor, setColor: { book.wallColor = $0 })
        }
        .padding(16)
        .fixedSize()
    }
}

/// A buddy's settings, from its icon: its model, plus icon, window color and
/// background pattern once the chat is saved.
struct BuddyStyleView: View {
    let sessionId: String?
    var chat: Chat?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let chat {
                ModelPicker(chat: chat)
                    .fixedSize()
                    .padding(.horizontal, 10)
            }
            if let sessionId {
                StyleEditor(icon: BuddyIcons.icon(for: sessionId), setIcon: { BuddyIcons.set($0, for: sessionId) },
                            motif: BuddyIcons.wall(for: sessionId), setMotif: { BuddyIcons.setWall($0, for: sessionId) },
                            colors: Tint.all.map { ($0.name, $0.hue) },
                            color: Tints.saved(sessionId)?.name ?? "",
                            setColor: { if let t = Tints.named($0) { Tints.keep(t, for: sessionId) } })
            }
        }
        .padding(.top, 10)
        .padding(.bottom, sessionId == nil ? 10 : 0)
    }
}

/// A chat's model: the default, or a family of its own.
struct ModelPicker: View {
    let chat: Chat

    var body: some View {
        Picker("Model", selection: Binding(get: { chat.modelOverride ?? "" },
                                           set: { chat.setModel($0.isEmpty ? nil : $0) })) {
            Text(Models.fallback.map { "Use Default (\(Models.label($0)))" } ?? "Use Default").tag("")
            Divider()
            ForEach(AgentModel.all) { Text($0.label).tag($0.alias) }
        }
    }
}

/// Tabs for picking an icon, and a color plus tiled pattern for the background.
struct StyleEditor: View {
    let icon: String
    let setIcon: (String) -> Void
    let motif: String
    let setMotif: (String) -> Void
    let colors: [(name: String, hue: Double)]
    let color: String
    let setColor: (String) -> Void
    @State private var tab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $tab) {
                Text("Buddy Icon").tag(0)
                Text("Background").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            if tab == 0 {
                BuddyIconPicker(selected: icon, pick: setIcon)
            } else {
                HStack(spacing: 8) {
                    ForEach(colors, id: \.name) { c in
                        Button { setColor(c.name) } label: {
                            Wallpaper(motif: "", hue: c.hue)
                                .frame(width: 26, height: 26)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(c.name == color ? Color.accentColor : .secondary.opacity(0.4),
                                                               lineWidth: c.name == color ? 3 : 1))
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .help(c.name.capitalized)
                    }
                    Spacer()
                    Button("Plain") { setMotif("") }
                        .disabled(motif.isEmpty)
                }
                .padding(.horizontal, 10)
                Text("Pick a pattern to tile behind the icon.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                BuddyIconPicker(selected: motif, pick: setMotif)
            }
        }
    }
}
