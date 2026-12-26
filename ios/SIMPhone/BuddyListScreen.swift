import SwiftUI
import SIMCore

/// Buddy List dialogs and haptics. Rows hold a reference but never read it in
/// `body`, so opening a dialog doesn't redraw them.
@MainActor
@Observable
final class BuddyListUI {
    var renaming: Wire.Buddy?
    var moving: Wire.Buddy?
    var renamingGroup: String?
    /// `.some(nil)` adds an empty group; `.some(buddy)` also moves the buddy into it.
    var addingGroupFor: Wire.Buddy??
    var deletingGroup: String?
    var deleting: Wire.Buddy?
    var deletePermanently = false
    /// The chat whose style sheet is open.
    var styling: String?
    var composing = false
    /// Open Merge Chats sheet, with the chats ticked when it opened.
    var merging: MergeRequest?
    var nameField = ""
    var collapsed: Set<String> = []
    /// Bumped on each action, to play a light tap.
    private(set) var taps = 0

    struct MergeRequest: Identifiable {
        let id = UUID()
        let preselected: [String]
    }

    /// The Mac's catch-all group: it can't be renamed or deleted, and it's hidden while empty.
    static let fallbackGroup = "Buddies"

    func tap() { taps += 1 }

    func rename(_ b: Wire.Buddy) {
        nameField = b.screenName
        renaming = b
    }

    func renameGroup(_ g: String) {
        nameField = g
        renamingGroup = g
    }

    func newGroup(for b: Wire.Buddy? = nil) {
        nameField = ""
        addingGroupFor = .some(b)
    }

    func askDelete(_ b: Wire.Buddy, permanently: Bool) {
        deletePermanently = permanently
        deleting = b
    }

    func merge(_ ids: [String] = []) { merging = MergeRequest(preselected: ids) }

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

/// The Buddy List: chats grouped like on the Mac, themed with the app's coral.
/// Tap a buddy to open the chat; swipe or long-press for more.
struct BuddyListScreen: View {
    private var link = PhoneLink.shared
    @State private var ui = BuddyListUI()
    @State private var confirmUnpair = false
    /// `-open <chat>` at launch starts inside that chat (for screenshots).
    @State private var path: [String] = UserDefaults.standard.string(forKey: "open").map { [$0] } ?? []
    /// A chat started from the New IM sheet, opened once the sheet is gone.
    @State private var startedChat: String?

    var body: some View {
        @Bindable var ui = ui
        let me = Tint.coral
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
                    } else if link.buddies.isEmpty && !link.signedOn {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Connecting to \(link.macName ?? "your Mac")…")
                        }
                        .font(.footnote)
                        .padding(10)
                        .frame(maxWidth: .infinity)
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
                            titleVisibility: .visible, presenting: ui.moving) { b in
            ForEach(link.groupNames.filter { $0 != b.group }, id: \.self) { g in
                Button(g) { ui.move(b, to: g) }
            }
            if link.canManage {
                Button("New Group…") { ui.newGroup(for: b) }
            }
        }
        .alert("Rename Group", isPresented: isSet($ui.renamingGroup)) {
            TextField("Group name", text: $ui.nameField)
            Button("Rename") {
                if let g = ui.renamingGroup {
                    link.renameGroup(g, to: ui.nameField)
                    ui.tap()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("New Group", isPresented: isSet($ui.addingGroupFor)) {
            TextField("Group name", text: $ui.nameField)
            Button("Add") { addGroup() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete the group \"\(ui.deletingGroup ?? "")\"?", isPresented: isSet($ui.deletingGroup),
                            titleVisibility: .visible, presenting: ui.deletingGroup) { g in
            Button("Delete Group", role: .destructive) {
                link.deleteGroup(g)
                ui.tap()
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its buddies move to \(BuddyListUI.fallbackGroup).")
        }
        .confirmationDialog(ui.deletePermanently ? "Permanently delete \"\(ui.deleting?.title ?? "")\"?"
                                                 : "Delete \"\(ui.deleting?.title ?? "")\"?",
                            isPresented: isSet($ui.deleting), titleVisibility: .visible, presenting: ui.deleting) { b in
            Button(ui.deletePermanently ? "Delete Permanently" : "Move to Trash", role: .destructive) {
                link.delete(b.id, summarize: !ui.deletePermanently, permanently: ui.deletePermanently)
                ui.tap()
            }
            Button("Cancel", role: .cancel) {}
        } message: { b in
            Text(ui.deletePermanently ? "The conversation is erased right away. This can't be undone."
                 : link.agentCan(.memory, b.agent) ? "Your buddy first saves what this chat decided and built to memory, so future chats in the same folder still know it. Then the conversation moves to the Trash."
                 : "The conversation moves to the Trash. You can put it back from there until you empty the Trash.")
        }
        .sheet(isPresented: $ui.composing, onDismiss: openStarted) {
            NewChatSheet { startedChat = $0 }
        }
        .sheet(item: $ui.merging) { MergeSheet(preselected: $0.preselected) }
        .sheet(isPresented: isSet($ui.styling)) {
            if let chat = ui.styling { BuddyStyleSheet(chat: chat) }
        }
        .unpairDialog(from: link.macName ?? "your Mac", isPresented: $confirmUnpair, confirm: "Unpair")
        // A chat deleted on the Mac closes here too.
        .onChange(of: link.buddies) {
            path.removeAll { link.buddy($0) == nil }
            openTapped()
        }
        .onChange(of: link.tappedChat, initial: true) { openTapped() }
        #if DEBUG
        .onAppear(perform: debugLaunch)
        #endif
    }

    /// Adds the group from the New Group alert, then moves the buddy it was opened for into it.
    private func addGroup() {
        let name = ui.nameField.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        link.addGroup(name)
        if case .some(.some(let b)) = ui.addingGroupFor { link.move(b.id, to: name) }
        ui.tap()
    }

    /// Opens the chat of a tapped notification once its buddy is in the list.
    private func openTapped() {
        guard let chat = link.tappedChat, link.buddy(chat) != nil else { return }
        link.tappedChat = nil
        path = [chat]
    }

    private func openStarted() {
        guard let chat = startedChat else { return }
        startedChat = nil
        path = [chat]
    }

    #if DEBUG
    /// `-sheet newChat|merge|style|newGroup|deleteGroup|delete` opens that dialog and
    /// `-notice <text>` shows a notice at launch (for screenshots).
    private func debugLaunch() {
        let d = UserDefaults.standard
        if let text = d.string(forKey: "notice") { link.notice = PhoneLink.Notice(text: text, done: false) }
        let first = link.buddies.first
        switch d.string(forKey: "sheet") {
        case "newChat": ui.composing = true
        case "merge": ui.merge(first.map { [$0.id] } ?? [])
        case "style": ui.styling = first?.id
        case "newGroup": ui.newGroup(for: first)
        case "deleteGroup": ui.deletingGroup = link.groupNames.last
        case "delete": if let first { ui.askDelete(first, permanently: false) }
        default: break
        }
    }
    #endif

    /// The groups and buddies in a rounded box, like the Mac's.
    private func list(_ me: Tint) -> some View {
        let groups = link.groups.filter { $0.name != BuddyListUI.fallbackGroup || !$0.buddies.isEmpty }
        let names = groups.map(\.name)
        let manage = link.canManage
        return List {
            ForEach(Array(groups.enumerated()), id: \.element.name) { i, group in
                let open = !ui.collapsed.contains(group.name)
                GroupHeader(name: group.name, online: group.buddies.filter(\.online).count,
                            total: group.buddies.count, open: open, accent: me.color, ui: ui)
                    .groupActions(group.name, members: group.buddies.map(\.id), first: i == 0,
                                  last: i == groups.count - 1, manage: manage, ui: ui)
                if open {
                    ForEach(group.buddies) { b in
                        NavigationLink(value: b.id) { BuddyRow(buddy: b) }
                            .buddyActions(b, groups: names, manage: manage, ui: ui)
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
        ToolbarItem(placement: .principal) {
            Text(link.hasProfile ? "\(link.profile.titleName)'s Buddy List" : "Buddy List")
                .font(.headline)
                .foregroundStyle(me.color)
        }
        if link.canManage {
            ToolbarItem(placement: .topBarLeading) {
                Button("New IM", systemImage: "square.and.pencil") { ui.composing = true }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if link.canManage {
                    Section {
                        Button("New Group…", systemImage: "folder.badge.plus") { ui.newGroup() }
                        Button("Merge Chats…", systemImage: "arrow.triangle.merge") { ui.merge() }
                    }
                    Picker(selection: Binding(get: { link.settings?.defaultModel ?? "" },
                                              set: { link.setDefaultModel($0) })) {
                        Text(defaultModelLabel).tag("")
                        Divider()
                        ForEach(link.models) { Text($0.label).tag($0.alias) }
                    } label: {
                        Label("Default Model", systemImage: "cpu")
                    }
                    .pickerStyle(.menu)
                }
                if let mac = link.macName, !link.demo {
                    Section(link.viaRelay ? "Paired with \(mac), via relay" : "Paired with \(mac)") {
                        Button("Unpair…", systemImage: "link", role: .destructive) { confirmUnpair = true }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Account")
        }
    }

    /// The CLI's own default, with what it resolves to when the Mac says.
    private var defaultModelLabel: String {
        guard link.settings?.defaultModel?.isEmpty ?? true, let l = link.settings?.defaultModelLabel else {
            return "Use Default"
        }
        return "Use Default (\(l))"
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
/// of its color sweeping across it; a terminal marks a chat open in another app.
private struct BuddyRow: View {
    let buddy: Wire.Buddy

    var body: some View {
        let b = buddy
        let tint = b.look
        HStack(spacing: 10) {
            Silhouette(icon: IconCatalog.person, color: b.online ? tint.color : Color.gray.opacity(0.5), size: 16)
            BuddyIcon(icon: b.icon, tint: tint, size: 40)
                .saturation(b.online ? 1 : 0)
                .opacity(b.online ? 1 : 0.5)
            MarqueeText(text: b.screenName, color: tint.color, active: b.busy, pace: b.pace ?? Pace.normal)
                .font(.body.weight(b.online ? .semibold : .regular))
                .foregroundStyle(b.online ? Color.primary : Color.secondary)
                .lineLimit(1)
            if b.elsewhere == true {
                Image(systemName: "terminal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        // Nested under the group's name, like an opened outline.
        .padding(.leading, 16)
        .accessibilityElement(children: .combine)
        .accessibilityValue(b.elsewhere == true ? "Running in another window, read-only here"
                            : b.busy ? "Working" : b.online ? "Online" : "Offline")
        .accessibilityHint(b.title)
    }
}

private extension View {
    /// Swipe for Rename, Move and Delete; long-press for those plus Copy Screen Name,
    /// and with `manage`, Edit Style, Merge, New Group and Delete Permanently.
    func buddyActions(_ b: Wire.Buddy, groups: [String], manage: Bool, ui: BuddyListUI) -> some View {
        swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if manage {
                Button("Delete", systemImage: "trash") { ui.askDelete(b, permanently: false) }
                    .tint(.red)
            }
            Button("Move", systemImage: "folder") { ui.moving = b }
                .tint(.gray)
            Button("Rename", systemImage: "pencil") { ui.rename(b) }
        }
        .contextMenu {
            Button("Copy Screen Name", systemImage: "doc.on.doc") { ui.copyName(b) }
            Divider()
            Button("Rename…", systemImage: "pencil") { ui.rename(b) }
            if manage {
                Button("Edit Style…", systemImage: "paintpalette") { ui.styling = b.id }
            }
            Menu("Move to", systemImage: "folder") {
                ForEach(groups, id: \.self) { g in
                    Button(g) { ui.move(b, to: g) }.disabled(g == b.group)
                }
                if manage {
                    Divider()
                    Button("New Group…", systemImage: "folder.badge.plus") { ui.newGroup(for: b) }
                }
            }
            if manage {
                Button("Merge…", systemImage: "arrow.triangle.merge") { ui.merge([b.id]) }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { ui.askDelete(b, permanently: false) }
                Button("Delete Permanently", systemImage: "trash.slash", role: .destructive) {
                    ui.askDelete(b, permanently: true)
                }
            }
        }
    }

    /// Long-press a group for New Group, Rename, Merge This Group, Move Up and Down, and Delete.
    @ViewBuilder
    func groupActions(_ name: String, members: [String], first: Bool, last: Bool, manage: Bool,
                      ui: BuddyListUI) -> some View {
        if manage {
            let fixed = name == BuddyListUI.fallbackGroup
            contextMenu {
                Button("New Group…", systemImage: "folder.badge.plus") { ui.newGroup() }
                if !fixed {
                    Button("Rename Group…", systemImage: "pencil") { ui.renameGroup(name) }
                }
                if members.count > 1 {
                    Button("Merge This Group…", systemImage: "arrow.triangle.merge") { ui.merge(members) }
                }
                Button("Move Up", systemImage: "arrow.up") {
                    PhoneLink.shared.moveGroup(name, by: -1)
                    ui.tap()
                }
                .disabled(first)
                Button("Move Down", systemImage: "arrow.down") {
                    PhoneLink.shared.moveGroup(name, by: 1)
                    ui.tap()
                }
                .disabled(last)
                if !fixed {
                    Divider()
                    Button("Delete Group…", systemImage: "trash", role: .destructive) { ui.deletingGroup = name }
                }
            }
        } else {
            self
        }
    }
}

/// The chat's agent as a one-color icon; a person from Macs that don't say which agent.
struct AgentMark: View {
    let icon: String?
    let color: Color
    var size: CGFloat = 16

    var body: some View {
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
