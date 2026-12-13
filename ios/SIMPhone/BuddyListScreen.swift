import SwiftUI
import SIMCore

/// Buddy List dialogs and haptics. Rows hold a reference but never read it in
/// `body`, so opening a dialog doesn't redraw them.
@MainActor
@Observable
final class BuddyListUI {
    var renaming: Wire.Buddy?
    var moving: Wire.Buddy?
    var nameField = ""
    var collapsed: Set<String> = []
    /// Bumped on each action, to play a light tap.
    private(set) var taps = 0

    func tap() { taps += 1 }

    func rename(_ b: Wire.Buddy) {
        nameField = b.screenName
        renaming = b
    }

    func toggle(_ group: String) {
        if collapsed.contains(group) { collapsed.remove(group) } else { collapsed.insert(group) }
        tap()
    }

    func copyName(_ b: Wire.Buddy) {
        UIPasteboard.general.string = b.screenName
        tap()
    }

    func move(_ b: Wire.Buddy, to group: String) {
        PhoneLink.shared.move(b.id, to: group)
        tap()
    }
}

/// The Buddy List: chats grouped like on the Mac, themed with the profile color.
/// Tap a buddy to open the chat; swipe or long-press for more.
struct BuddyListScreen: View {
    private var link = PhoneLink.shared
    @State private var ui = BuddyListUI()
    @State private var confirmUnpair = false
    /// `-open <chat>` at launch starts inside that chat (for screenshots).
    @State private var path: [String] = UserDefaults.standard.string(forKey: "open").map { [$0] } ?? []

    var body: some View {
        @Bindable var ui = ui
        let me = link.profile.tint
        NavigationStack(path: $path) {
            list(me)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .background(me.body.ignoresSafeArea())
                .safeAreaInset(edge: .top) {
                    if let p = link.problem {
                        Label(p, systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .padding(10)
                            .frame(maxWidth: .infinity)
                            .background(.yellow.opacity(0.25))
                            .onTapGesture { link.resume() }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: String.self) { ChatScreen(chat: $0) }
                .toolbar { toolbar(me) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: ui.taps)
        .alert("Rename Buddy", isPresented: isSet($ui.renaming)) {
            TextField("Screen name", text: $ui.nameField)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Rename") {
                if let b = ui.renaming {
                    link.rename(b.id, to: ui.nameField)
                    ui.tap()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("3 to 16 letters, numbers or underscores.") }
        .confirmationDialog("Move \(ui.moving?.screenName ?? "") to", isPresented: isSet($ui.moving),
                            titleVisibility: .visible) {
            if let b = ui.moving {
                ForEach(link.groups.map(\.name).filter { $0 != b.group }, id: \.self) { g in
                    Button(g) { ui.move(b, to: g) }
                }
            }
        }
        .confirmationDialog("Unpair from \(link.macName ?? "your Mac")?", isPresented: $confirmUnpair,
                            titleVisibility: .visible) {
            Button("Sign Off and Unpair", role: .destructive) { link.unpair() }
        } message: {
            Text("To use SIM again, scan the pairing code on your Mac.")
        }
        // A chat deleted on the Mac closes here too.
        .onChange(of: link.buddies) {
            path.removeAll { link.buddy($0) == nil }
        }
    }

    /// The groups and buddies in a rounded box, like the Mac's.
    private func list(_ me: Tint) -> some View {
        let groups = link.groups
        let names = groups.map(\.name)
        return List {
            ForEach(groups, id: \.name) { group in
                let open = !ui.collapsed.contains(group.name)
                GroupHeader(name: group.name, online: group.buddies.filter(\.online).count,
                            total: group.buddies.count, open: open, accent: me.color, ui: ui)
                if open {
                    ForEach(group.buddies) { b in
                        NavigationLink(value: b.id) { BuddyRow(buddy: b) }
                            .buddyActions(b, groups: names, ui: ui)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 2, leading: 14, bottom: 2, trailing: 14))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 44)
        .refreshable { await link.refresh() }
        .background(me.surface)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(me.border, lineWidth: 1)
        }
        .tint(me.color)
    }

    @ToolbarContentBuilder
    private func toolbar(_ me: Tint) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Sign Off") { link.signOff() }.tint(me.color)
        }
        ToolbarItem(placement: .principal) {
            Text("\(link.profile.name)'s Buddy List")
                .font(.headline)
                .foregroundStyle(me.color)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if let mac = link.macName, !link.demo {
                    Section(link.viaRelay ? "Paired with \(mac), via relay" : "Paired with \(mac)") {
                        Button("Unpair…", systemImage: "link", role: .destructive) { confirmUnpair = true }
                    }
                }
                Button("Sign Off", systemImage: "rectangle.portrait.and.arrow.right") { link.signOff() }
            } label: {
                BuddyIcon(icon: link.profile.icon, tint: me, size: 30)
            }
            .accessibilityLabel("Account")
        }
    }

    private func isSet<T>(_ b: Binding<T?>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue != nil }, set: { if !$0 { b.wrappedValue = nil } })
    }
}

/// A collapsible group header with an online/total count.
private struct GroupHeader: View {
    let name: String, online: Int, total: Int, open: Bool
    let accent: Color
    let ui: BuddyListUI

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { ui.toggle(name) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: open ? "arrowtriangle.down.fill" : "arrowtriangle.right.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(accent)
                    .frame(width: 14)
                Text("\(name) (\(online)/\(total))")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(online) of \(total) online")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
    }
}

/// One buddy: presence, icon, and screen name. A busy buddy's name has a band
/// of its color sweeping across it.
private struct BuddyRow: View {
    let buddy: Wire.Buddy

    var body: some View {
        let b = buddy
        let tint = b.look
        HStack(spacing: 10) {
            Image(systemName: "person.fill")
                .font(.system(size: 13))
                .foregroundStyle(b.online ? tint.color : Color.gray.opacity(0.5))
                .frame(width: 14)
            BuddyIcon(icon: b.icon, tint: tint, size: 40)
                .saturation(b.online ? 1 : 0)
                .opacity(b.online ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(text: b.screenName, color: tint.color, active: b.busy)
                    .font(.body.weight(b.online ? .semibold : .regular))
                    .foregroundStyle(b.online ? Color.primary : Color.secondary)
                    .lineLimit(1)
                Text(b.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityValue(b.busy ? "Working" : b.online ? "Online" : "Offline")
    }
}

private extension View {
    /// Swipe for Rename and Move; long-press for those plus Copy Screen Name.
    func buddyActions(_ b: Wire.Buddy, groups: [String], ui: BuddyListUI) -> some View {
        swipeActions(edge: .trailing) {
            Button("Move", systemImage: "folder") { ui.moving = b }
                .tint(.gray)
            Button("Rename", systemImage: "pencil") { ui.rename(b) }
        }
        .contextMenu {
            Button("Copy Screen Name", systemImage: "doc.on.doc") { ui.copyName(b) }
            Divider()
            Button("Rename…", systemImage: "pencil") { ui.rename(b) }
            Menu("Move to", systemImage: "folder") {
                ForEach(groups, id: \.self) { g in
                    Button(g) { ui.move(b, to: g) }.disabled(g == b.group)
                }
            }
        }
    }
}
