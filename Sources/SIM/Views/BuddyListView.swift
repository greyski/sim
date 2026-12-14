import SIMCore
import SwiftUI
import UniformTypeIdentifiers

/// Transient Buddy List UI state: the open dialog, its text field, and collapsed groups.
/// Rows hold a reference but never read it in `body`, so dialog changes don't redraw them.
@MainActor
@Observable
final class BuddyListUI {
    var renaming: Buddy?
    var renamingGroup: String?
    /// `.some(nil)` adds an empty group; `.some(buddy)` also moves the buddy into it.
    var addingGroupFor: Buddy??
    var nameField = ""
    var deleting: Buddy?
    var deletePermanently = false
    var summarizing: Buddy?
    var problem: String?
    /// Result of Check for Updates when it can't offer an in-app update.
    var notice: String?

    func checkForUpdates() {
        Task {
            let u = Updater.shared
            if let v = await u.check() {
                if !u.isInstalledCopy { notice = "SIM \(v) is available. This copy isn't in Applications, so update it with the install line." }
            } else {
                notice = "SIM \(u.current) is the latest version."
            }
        }
    }
    /// Open Merge Chats sheet, with the chats ticked when it opened.
    var merging: MergeRequest?

    struct MergeRequest: Identifiable {
        let id = UUID()
        let preselected: [String]
    }

    func merge(_ ids: [String] = []) { merging = MergeRequest(preselected: ids) }

    private(set) var collapsed: Set<String> =
        Set((Paths.defaults.string(forKey: "collapsedGroups") ?? "")
            .split(separator: "\n").map(String.init))

    func toggle(_ g: String) {
        if collapsed.contains(g) { collapsed.remove(g) } else { collapsed.insert(g) }
        Paths.defaults.set(collapsed.sorted().joined(separator: "\n"), forKey: "collapsedGroups")
    }

    func rename(_ b: Buddy) { nameField = ScreenNameBook.shared.names[b.id] ?? ""; renaming = b }
    func renameGroup(_ g: String) { nameField = g; renamingGroup = g }
    func newGroup(for b: Buddy? = nil) { nameField = ""; addingGroupFor = .some(b) }

    /// Opens the delete confirmation, or reports why the chat can't be deleted.
    func askDelete(_ b: Buddy, permanently: Bool) {
        if let p = AppState.shared.elsewhereProblem(b, fresh: false) {
            problem = p
            return
        }
        deletePermanently = permanently
        deleting = b
    }

    /// Skips the (recoverable) Delete confirmation; Delete Permanently always asks.
    static let skipDeleteKey = "skipDeleteConfirm"

    /// Starts Delete with Summary, confirming first unless the user opted out.
    func askSummaryDelete(_ b: Buddy) {
        if let p = AppState.shared.elsewhereProblem(b, fresh: false) {
            problem = p
            return
        }
        if Paths.defaults.bool(forKey: Self.skipDeleteKey) { summaryDelete(b) } else { summarizing = b }
    }

    func summaryDelete(_ b: Buddy) {
        Task { if let p = await AppState.shared.deleteWithSummary(b) { problem = p } }
    }
}

/// The Buddy List window: saved sessions as buddies in collapsible groups.
/// Headers and rows are separate views so a presence change redraws only its own row.
struct BuddyListView: View {
    private var state = AppState.shared
    private var auth = Auth.shared
    @State private var ui = BuddyListUI()
    @AppStorage(BuddyListUI.skipDeleteKey, store: Paths.defaults) private var skipDeleteConfirm = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    private static let screenName: String = {
        let full = NSFullUserName()
        return full.split(separator: " ").first.map(String.init) ?? NSUserName()
    }()

    var body: some View {
        @Bindable var ui = ui
        VStack(spacing: 0) {
            LogoBanner(status: !state.summarizing.isEmpty ? "Writing a summary…" : nil)
            list
            if let problem = PhoneAccess.shared.problem { PhoneNote(problem: problem) }
            if Updater.shared.isInstalledCopy, let version = Updater.shared.available { UpdateNote(version: version) }
            if let limits = Usage.shared.limits { UsageMeter(limits: limits) }
            bottomBar
        }
        .frame(minWidth: 240, idealWidth: 270, minHeight: 360, idealHeight: 600)
        .navigationTitle("\(Self.screenName)'s Buddy List")
        .simWindow(.buddyList(BuddyIconBook.shared.tint)) { w in
            AppState.shared.buddyWindow = w
            AppState.shared.openConnections = { openWindow(id: "connections") }
            AppState.shared.openProfile = { openWindow(id: "profile") }
            w.setFrameAutosaveName("BuddyList")
        }
        .task(id: state.buddies.count) {
            let buddies = state.buddies.map { ($0.id, $0.title) }
            ScreenNames.backfill(buddies)
            BuddyIcons.backfill(buddies)
        }
        .onChange(of: auth.state) {
            if auth.state == .signedOut {
                openWindow(id: "signon")
                dismissWindow(id: "buddies")
            }
        }
        .alert("Rename Buddy", isPresented: isSet($ui.renaming)) {
            TextField("Screen name", text: $ui.nameField)
            Button("Rename") {
                if let b = ui.renaming, !ScreenNames.rename(b.id, to: ui.nameField) {
                    ui.problem = "Screen names are 3 to 16 letters, numbers or underscores, starting with a letter."
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("3 to 16 letters, numbers or underscores.") }
        .alert("Rename Group", isPresented: isSet($ui.renamingGroup)) {
            TextField("Group name", text: $ui.nameField)
            Button("Rename") { if let g = ui.renamingGroup { state.renameGroup(g, to: ui.nameField) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("New Group", isPresented: isSet($ui.addingGroupFor)) {
            TextField("Group name", text: $ui.nameField)
            Button("Add") {
                if case .some(.some(let b)) = ui.addingGroupFor { state.move(b.id, to: ui.nameField) }
                else { state.addGroup(ui.nameField) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(ui.deletePermanently ? "Permanently delete \"\(ui.deleting?.title ?? "")\"?"
                                                 : "Delete \"\(ui.deleting?.title ?? "")\"?",
                            isPresented: isSet($ui.deleting)) {
            Button(ui.deletePermanently ? "Delete Permanently" : "Move to Trash", role: .destructive) {
                if let b = ui.deleting { ui.problem = state.delete(b, permanently: ui.deletePermanently) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(ui.deletePermanently
                 ? "The conversation is erased right away. This can't be undone."
                 : "The conversation moves to the Trash. You can put it back from there until you empty the Trash.")
        }
        .confirmationDialog("Delete \"\(ui.summarizing?.title ?? "")\"?",
                            isPresented: isSet($ui.summarizing)) {
            Button("Move to Trash", role: .destructive) {
                if let b = ui.summarizing { ui.summaryDelete(b) }
            }
            Button("Cancel", role: .cancel) {}
                .dialogSuppressionToggle("Don't ask again", isSuppressed: $skipDeleteConfirm)
        } message: {
            Text("Your buddy first saves what this chat decided and built to memory, so future chats in the same folder still know it. Then the conversation moves to the Trash.")
        }
        .sheet(item: $ui.merging) { MergeSheet(preselected: $0.preselected) }
        .alert(ui.notice ?? "", isPresented: isSet($ui.notice)) { Button("OK", role: .cancel) {} }
        .alert("Can't Delete", isPresented: isSet($ui.problem)) {
            Button("OK", role: .cancel) {}
        } message: { Text(ui.problem ?? "") }
    }

    private func isSet<T>(_ b: Binding<T?>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue != nil }, set: { if !$0 { b.wrappedValue = nil } })
    }

    // MARK: List

    /// All groups, minus the fallback group when it's empty.
    private var shownGroups: [String] {
        state.groups.groups.filter { $0 != GroupStore.fallback || !(state.members[$0] ?? []).isEmpty }
    }

    private var list: some View {
        let groups = shownGroups
        let collapsed = ui.collapsed
        let classic = Classic.shared.on
        let me = BuddyIconBook.shared.tint
        return FadingScrollView(fade: classic ? nil : me.surface) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(groups, id: \.self) { g in
                    let m = state.members[g] ?? []
                    GroupHeader(name: g, members: m, collapsed: collapsed.contains(g), ui: ui)
                    if !collapsed.contains(g) {
                        ForEach(m) { b in BuddyRow(buddy: b, group: g, groups: groups, ui: ui) }
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .classicBox(fill: me.surface, radius: 10, border: me.border)
        .padding(.horizontal, 6)
        .padding(.top, 6)
    }

    // MARK: Bottom bar

    /// Eight actions in two even rows of four; the window is too narrow for one.
    private var bottomBar: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 6) {
            GridRow {
                barButton("IM", icon: "im", fallback: "square.and.pencil", help: "New IM") {
                    IMWindows.show(IMRef.fresh())
                }
                barButton("Group", icon: "group", fallback: "folder.badge.plus", help: "New Group") {
                    ui.newGroup()
                }
                barButton("Merge", icon: "merge", fallback: "arrow.triangle.merge", help: "Merge Chats") {
                    ui.merge()
                }
                barButton("Profile", icon: "profile", fallback: "person.crop.circle", help: "My Profile") {
                    openWindow(id: "profile")
                }
            }
            GridRow {
                barButton("Connect", icon: "connect", fallback: "powerplug", help: "Connections") {
                    openWindow(id: "connections")
                }
                barButton("Pair", icon: "pair", fallback: "iphone", help: "Pair iPhone") {
                    openWindow(id: "pair")
                }
                barButton("Update", icon: "update", fallback: "arrow.triangle.2.circlepath",
                          help: "Check for Updates") {
                    ui.checkForUpdates()
                }
                barButton("Sign Off", icon: "signoff", fallback: "rectangle.portrait.and.arrow.right",
                          help: auth.account.map { "Signed on as \($0)" } ?? "Sign Off") {
                    auth.signOff()
                }
            }
        }
        .foregroundStyle(Classic.shared.on ? Color.black : BuddyIconBook.shared.tint.color)
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }

    private func barButton(_ title: String, icon: String, fallback: String, help: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) { BarLabel(title: title, icon: icon, fallback: fallback) }
            .buttonStyle(.plain)
            .help(help)
    }
}

/// Moves dropped buddy ids into a group, ignoring unknown ids. Returns whether anything moved.
@MainActor
private func dropBuddies(_ ids: [String], into group: String) -> Bool {
    let real = ids.filter { AppState.shared.buddy($0) != nil }
    real.forEach { AppState.shared.move($0, to: group) }
    return !real.isEmpty
}

/// A collapsible group header with an online/total count; also a drop target for buddies.
private struct GroupHeader: View {
    let name: String
    let members: [Buddy]
    let collapsed: Bool
    let ui: BuddyListUI
    @State private var targeted = false

    var body: some View {
        let state = AppState.shared
        let open = members.filter { state.isOnline($0.id) }.count
        Button { ui.toggle(name) } label: {
            HStack(spacing: 4) {
                Image(systemName: collapsed ? "arrowtriangle.right.fill" : "arrowtriangle.down.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Classic.shared.on ? Color.black : BuddyIconBook.shared.tint.color)
                Text("\(name) (\(open)/\(members.count))")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(targeted ? Theme.band : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dropDestination(for: String.self) { ids, _ in
            dropBuddies(ids, into: name)
        } isTargeted: { targeted = $0 }
        .contextMenu {
            Button("New Group…") { ui.newGroup() }
            if name != GroupStore.fallback {
                Button("Rename Group…") { ui.renameGroup(name) }
            }
            if members.count > 1 {
                Button("Merge This Group…") { ui.merge(members.map(\.id)) }
            }
            Button("Move Up") { state.moveGroup(name, by: -1) }
            Button("Move Down") { state.moveGroup(name, by: 1) }
            if name != GroupStore.fallback {
                Divider()
                Button("Delete Group", role: .destructive) { state.deleteGroup(name) }
            }
        }
    }
}

/// One buddy: presence icon, name, and a context menu. Clicking opens its IM window.
private struct BuddyRow: View {
    let buddy: Buddy
    let group: String
    let groups: [String]
    let ui: BuddyListUI
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let b = buddy
        let p = AppState.shared.presence(b.id)
        Button {
            IMWindows.show(IMRef(key: b.id))
        } label: {
            HStack(spacing: 6) {
                let lit = Classic.shared.on ? Classic.online : (Tints.saved(b.id)?.color ?? Theme.accent)
                Image(systemName: "person.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(p.isOn || p.busy ? lit : Color.gray.opacity(0.5))
                    .frame(width: 14)
                MarqueeText(text: ScreenNameBook.shared.names[b.id] ?? b.title, color: lit, active: p.busy, pace: p.pace)
                    .font(.system(size: 13, weight: p.isOn ? .semibold : .regular))
                    .foregroundStyle(p.isOn ? Color.primary : Color.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 22)
            .padding(.trailing, 8)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(b.id)
        .dropDestination(for: String.self) { ids, _ in
            dropBuddies(ids, into: group)
        }
        .contextMenu {
            Button("Copy Screen Name") { NSPasteboard.general.copy(ScreenNameBook.shared.names[b.id] ?? b.title) }
            Button("Copy Session ID") { NSPasteboard.general.copy(b.id) }
            Divider()
            Button("Rename…") { ui.rename(b) }
            Menu("Move to") {
                ForEach(groups, id: \.self) { g in
                    Button(g) { AppState.shared.move(b.id, to: g) }.disabled(g == group)
                }
                Divider()
                Button("New Group…") { ui.newGroup(for: b) }
            }
            Divider()
            Button("Delete", role: .destructive) { ui.askSummaryDelete(b) }
                .disabled(AppState.shared.summarizing.contains(b.id))
            Button("Delete Permanently", role: .destructive) { ui.askDelete(b, permanently: true) }
        }
        .help(b.title + "\n" + b.info + (p.elsewhere ? "\nRunning in another window (read-only here)" : ""))
    }
}

/// An icon over a caption filling its grid cell, so icons of different shapes
/// share a center line and captions share a baseline.
private struct BarLabel: View {
    let title: String
    let icon: String
    let fallback: String
    var body: some View {
        VStack(spacing: 2) {
            ActionIcon(name: icon, fallback: fallback, size: 34)
            Text(title).font(.caption).lineLimit(1)
        }
        .frame(minWidth: 52, maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

/// Shown when chats can't reach the phone app, with Set Up…, Try Again and close.
struct PhoneNote: View {
    let problem: String

    var body: some View {
        let phone = PhoneAccess.shared
        NoteCard(title: "Chats aren't reaching your phone", symbol: "iphone.slash", message: problem,
                 lineLimit: 3, closeHelp: "Hide until SIM is next opened", close: phone.dismiss) {
            Button("Set Up…") { phone.setUp() }
            Button("Try Again") { phone.retry() }
        }
    }
}

/// A newer SIM is out: Update installs it and restarts, What's New opens the release page.
struct UpdateNote: View {
    let version: String

    var body: some View {
        let updater = Updater.shared
        NoteCard(title: "SIM \(version) is available", symbol: "arrow.down.circle",
                 message: updater.problem ?? "SIM restarts to update; open chats come back.",
                 closeHelp: "Remind me next time", close: updater.dismiss) {
            Button(updater.working ? "Downloading…" : "Update") { updater.update() }
                .disabled(updater.working)
            if let notes = updater.notesURL {
                Button("What's New") { LinkOpener.openNow(notes) }
            }
        }
    }
}

/// How much of the usage allowance is spent, one thin bar per window, with
/// when each resets. Refreshes itself so a passed reset shows as fresh.
struct UsageMeter: View {
    let limits: UsageLimits

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(spacing: 5) {
                ForEach(limits.current(at: context.date)) { w in
                    row(w, now: context.date)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private func row(_ w: UsageLimits.Window, now: Date) -> some View {
        let color = Self.color(w)
        return HStack(spacing: 8) {
            Text(w.label)
                .frame(width: 70, alignment: .leading)
            if w.blocked {
                // Nothing more runs until then, so the reset time replaces the bar.
                Text("Until \(UsageLimits.resetText(w.resets, now: now))")
                    .foregroundStyle(color)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                ProgressView(value: min(max(w.used, 0), 1))
                    .progressViewStyle(.linear)
                    .tint(color)
                Text("\(w.percent)%")
                    .monospacedDigit()
                    .foregroundStyle(w.percent >= 75 ? color : Theme.ink)
                    .frame(width: 34, alignment: .trailing)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help("\(w.label) limit: \(w.percent)% used, resets \(UsageLimits.resetText(w.resets, now: now))")
    }

    static func color(_ w: UsageLimits.Window) -> Color {
        if w.blocked || w.percent >= 90 { return .red }
        if w.percent >= 75 { return .orange }
        return Classic.shared.on ? .black : BuddyIconBook.shared.tint.color
    }
}

/// A note above the Buddy List's bottom bar: a title with a close button,
/// a short message, and a row of link buttons.
struct NoteCard<Actions: View>: View {
    let title: String
    let symbol: String
    let message: String
    var lineLimit: Int?
    let closeHelp: String
    let close: () -> Void
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: symbol)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help(closeHelp)
            }
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(lineLimit)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) { actions }
                .buttonStyle(.link)
                .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noteBackground()
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }
}

extension View {
    /// The padded, softly shaded panel behind a note.
    func noteBackground() -> some View {
        padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Theme.band.opacity(0.7)))
    }
}
