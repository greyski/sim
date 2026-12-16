import SIMCore
import SwiftUI

/// Edits a buddy's icon, background pattern and color. Each pick goes to the Mac
/// right away; the preview follows the buddy list as the Mac sends it back.
struct BuddyStyleSheet: View {
    let chat: String
    private var link = PhoneLink.shared
    @Environment(\.dismiss) private var dismiss

    init(chat: String) { self.chat = chat }

    var body: some View {
        let buddy = link.buddy(chat)
        let icon = buddy?.icon ?? IconCatalog.robot
        let tint = buddy?.look ?? Tint.all[0]
        NavigationStack {
            VStack(spacing: 0) {
                StylePreview(icon: icon, motif: buddy?.wall ?? icon, tint: tint, name: buddy?.screenName ?? "")
                if link.canManage {
                    StyleEditor(icon: icon, setIcon: { link.setStyle(chat, icon: $0) },
                                motif: buddy?.wall ?? icon, setMotif: { link.setStyle(chat, wall: $0) },
                                color: tint, setColor: { link.setStyle(chat, tint: $0.name) })
                } else {
                    ReadOnlyNote()
                }
            }
            .navigationTitle("Buddy Style")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DoneButton { dismiss() } }
        }
    }
}

/// Edits your own icon, wallpaper and color, and the default model.
/// Your screen name comes from the Mac and only shows here.
struct ProfileSheet: View {
    private var link = PhoneLink.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = link.profile
        NavigationStack {
            VStack(spacing: 0) {
                StylePreview(icon: p.icon, motif: p.wallMotif, tint: p.tint, name: p.name)
                DefaultModelRow()
                Divider()
                if link.canManage {
                    StyleEditor(icon: p.icon, setIcon: { link.setProfile(icon: $0) },
                                motif: p.wallMotif, setMotif: { link.setProfile(wallMotif: $0) },
                                color: p.tint, setColor: { link.setProfile(wallColor: $0.name) })
                } else {
                    ReadOnlyNote()
                }
            }
            .navigationTitle("My Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { DoneButton { dismiss() } }
        }
    }
}

/// The model new chats start on: the CLI's own default or a family, as a menu,
/// or just the current one when the Mac can't take changes from here.
private struct DefaultModelRow: View {
    private var link = PhoneLink.shared

    /// The CLI's own default, with what it resolves to when the Mac says.
    private var useDefault: String {
        guard link.settings?.defaultModel?.isEmpty ?? true, let l = link.settings?.defaultModelLabel else {
            return "Use Default"
        }
        return "Use Default (\(l))"
    }

    private var current: String { link.settings?.defaultModel ?? "" }

    var body: some View {
        HStack {
            Text("Default Model")
            Spacer()
            if link.canManage {
                Picker("Default Model", selection: Binding(get: { current }, set: { link.setDefaultModel($0) })) {
                    Text(useDefault).tag("")
                    Divider()
                    ForEach(PhoneLink.shared.models) { Text($0.label).tag($0.alias) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            } else {
                Text(PhoneLink.shared.models.first { $0.alias == current }?.label ?? useDefault)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

/// An icon over its tiled pattern in its color, like a chat's header, with the name below.
private struct StylePreview: View {
    let icon: String
    let motif: String
    let tint: Tint
    let name: String

    var body: some View {
        VStack(spacing: 4) {
            BuddyIcon(icon: icon, tint: tint, size: 72, tile: false)
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            Text(name)
                .font(.headline)
                .foregroundStyle(tint.color)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(.background.opacity(0.8), in: Capsule())
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background { Wallpaper(motif: motif, hue: tint.hue) }
        .overlay(alignment: .bottom) { Rectangle().fill(tint.border).frame(height: 0.5) }
        .animation(.smooth(duration: 0.2), value: tint)
    }
}

/// Shown instead of the editors when the Mac's SIM is too old to take them.
private struct ReadOnlyNote: View {
    var body: some View {
        Text("Update SIM on your Mac to change this from your iPhone.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(24)
        Spacer()
    }
}

private struct DoneButton: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done", action: action).bold()
        }
    }
}

/// Tabs for the icon, the pattern tiled behind it, and its color.
/// Offers every `Tint`, the same set for the person and their buddies.
private struct StyleEditor: View {
    let icon: String
    let setIcon: (String) -> Void
    let motif: String
    let setMotif: (String) -> Void
    let color: Tint
    let setColor: (Tint) -> Void
    @State private var tab = Self.firstTab

    private enum Tab: String, CaseIterable { case icon = "Icon", pattern = "Pattern", color = "Color" }

    /// `-styleTab Pattern|Color` opens on that tab in debug builds (for screenshots).
    private static var firstTab: Tab {
        #if DEBUG
        UserDefaults.standard.string(forKey: "styleTab").flatMap(Tab.init(rawValue:)) ?? .icon
        #else
        .icon
        #endif
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            switch tab {
            case .icon: IconPicker(selected: icon, pick: setIcon)
            case .pattern: IconPicker(selected: motif, pick: setMotif, hint: "Pick an icon to tile behind yours.")
            case .color: TintPicker(motif: motif, selected: color, pick: setColor)
            }
        }
        .sensoryFeedback(.selection, trigger: [icon, motif, color.name])
    }
}

/// Every `Tint` as a swatch of the current pattern.
private struct TintPicker: View {
    let motif: String
    let selected: Tint
    let pick: (Tint) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 12)], spacing: 14) {
                ForEach(Tint.all, id: \.name) { c in
                    Button { pick(c) } label: {
                        VStack(spacing: 4) {
                            Wallpaper(motif: motif, hue: c.hue)
                                .frame(width: 56, height: 56)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(c == selected ? Color.accentColor : .secondary.opacity(0.4),
                                                               lineWidth: c == selected ? 3 : 1))
                            Text(c.name.capitalized)
                                .font(.caption)
                                .foregroundStyle(c == selected ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.name.capitalized)
                    .accessibilityAddTraits(c == selected ? .isSelected : [])
                }
            }
            .padding(16)
        }
    }
}

/// Every bundled icon, by category, with search.
private struct IconPicker: View {
    let selected: String
    let pick: (String) -> Void
    var hint: String?
    @State private var group: String
    @State private var query = ""

    /// Opens on the category holding `selected`.
    init(selected: String, pick: @escaping (String) -> Void, hint: String? = nil) {
        self.selected = selected
        self.pick = pick
        self.hint = hint
        _group = State(initialValue: IconCatalog.entries.first { $0.id == selected }?.group ?? IconCatalog.groups.first ?? "")
    }

    /// A symbol per emoji category.
    private static let symbols: [String: String] = [
        "Smileys & Emotion": "face.smiling", "People & Body": "hand.wave", "Animals & Nature": "pawprint",
        "Food & Drink": "fork.knife", "Travel & Places": "car", "Activities": "soccerball",
        "Objects": "lightbulb", "Symbols": "heart",
    ]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search icons", text: $query)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 16)
            if query.isEmpty {
                HStack(spacing: 0) {
                    ForEach(IconCatalog.groups, id: \.self) { g in
                        Button { group = g } label: {
                            Image(systemName: Self.symbols[g] ?? "square.grid.2x2")
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .picked(g == group)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(g == group ? Color.accentColor : .secondary)
                        .accessibilityLabel(g)
                    }
                }
                .padding(.horizontal, 12)
            }
            if let hint {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
            let items = IconCatalog.filter(group: group, query: query)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 4)], spacing: 4) {
                    ForEach(items, id: \.id) { e in
                        Button { pick(e.id) } label: {
                            Group {
                                if let i = IconCatalog.image(e.id) {
                                    Image(platformImage: i).resizable().interpolation(.high).scaledToFit().padding(5)
                                }
                            }
                            .frame(width: 46, height: 46)
                            .picked(e.id == selected)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(e.name)
                        .accessibilityAddTraits(e.id == selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
                if items.isEmpty {
                    Text("No icons match.").foregroundStyle(.secondary).padding(.top, 40)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .id(group + "|" + query)   // a new category or search starts at the top
        }
        .onDisappear { query = "" }   // a search lasts only while the picker is open
    }
}

private extension View {
    /// The highlight behind the chosen category or icon.
    func picked(_ on: Bool) -> some View {
        background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color.accentColor.opacity(0.25) : .clear))
    }
}
