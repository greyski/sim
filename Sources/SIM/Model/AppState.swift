import AppKit
import Observation
import Foundation

/// App-wide state behind the Buddy List: every saved session (buddy), its
/// group, its title, and whether it is open, busy, or live in another process.
///
/// - Buddies come from `SessionIndex.scan()` on a background task, rerun every
///   5 seconds and on demand. Liveness comes from the agent CLI's session
///   registry (~/.claude/sessions), which is also watched for immediate updates.
/// - Observed properties notify on every write, so each is assigned only when
///   its value actually changes; derived state (`members`, `titleById`, the
///   per-row `Presence` objects) is recomputed in `didSet`, never in view bodies.
/// - Ungrouped buddies are sorted into groups by the agent in batches; buddies the
///   person moves by hand are recorded as manual and never re-sorted.
/// - Main-actor only. Owns weak references to open IM windows for focusing,
///   placing and closing them.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    /// Running helper counts per open chat; checked before quitting.
    var helpersRunning: [ObjectIdentifier: Int] = [:]
    private(set) var buddies: [Buddy] = [] { didSet { indexBuddies(); regroup() } }
    private(set) var online: Set<String> = [] { didSet { regroup(); syncPresence() } }
    /// Sessions with a reply in progress.
    private(set) var busy: Set<String> = [] { didSet { syncPresence() } }
    private(set) var groups = GroupStore.load() { didSet { regroup() } }
    private(set) var sorting = false
    /// Sessions running outside SIM (a terminal, another app): read-only here.
    private(set) var liveElsewhere: Set<String> = [] { didSet { regroup(); syncPresence() } }
    /// Buddies per group, online ones first, then most recent.
    private(set) var members: [String: [Buddy]] = [:]
    /// Shown title per session. Observed (unlike `byId`) so IM window titles
    /// follow renames.
    private(set) var titleById: [String: String] = [:]

    @ObservationIgnored private var byId: [String: Buddy] = [:]
    @ObservationIgnored private var presences: [String: Presence] = [:]
    @ObservationIgnored private var windows: [String: WeakWindow] = [:]
    @ObservationIgnored private var titles = Titles.load()
    @ObservationIgnored weak var buddyWindow: NSWindow?
    /// Opens the Connections window; set by the Buddy List, which can open scenes.
    @ObservationIgnored var openConnections: (() -> Void)?
    @ObservationIgnored private var sortAttempted: Set<String> = []
    /// New chats still waiting for a generated title; skipped by auto-sort.
    @ObservationIgnored var pendingTitle: Set<String> = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var scanning = false
    /// New IMs opened this run, for "Buddy #n" numbering.
    @ObservationIgnored var newChats = 0
    @ObservationIgnored private var registryWatch: DispatchSourceFileSystemObject?

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            Task { @MainActor in AppState.shared.refresh() }
        }
        watchRegistry()
    }

    /// Watches ~/.claude/sessions (one <pid>.json per running session) so
    /// liveness updates between full scans.
    private func watchRegistry() {
        let path = Paths.agentHome.appendingPathComponent("sessions").path
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        src.setEventHandler { MainActor.assumeIsolated { AppState.shared.refreshLive() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        registryWatch = src
    }

    /// Re-reads only the live-session registry (cheap), not the transcripts.
    func refreshLive() {
        let elsewhere = Set(AppState.readLiveRegistry().filter { !AgentLink.ownPids.contains($0.pid) }.map(\.sessionId))
        if elsewhere != liveElsewhere {
            liveElsewhere = elsewhere
            Log.info("live elsewhere: \(elsewhere.count)")
        }
    }

    /// Rescans transcripts and the live registry off the main thread.
    func refresh() {
        guard !scanning else { return }
        scanning = true
        Task.detached(priority: .utility) {
            let list = SessionIndex.scan()
            let live = AppState.readLiveRegistry()
            await MainActor.run {
                let s = AppState.shared
                let elsewhere = Set(live.filter { !AgentLink.ownPids.contains($0.pid) }.map(\.sessionId))
                if elsewhere != s.liveElsewhere { s.liveElsewhere = elsewhere }
                let titled = s.applyTitles(list)
                if titled != s.buddies { s.buddies = titled }
                s.scanning = false
                s.autoSort()
            }
        }
    }

    func buddy(_ id: String) -> Buddy? { byId[id] }

    /// Online = open in SIM or running elsewhere (a terminal, another app).
    func isOnline(_ id: String) -> Bool { online.contains(id) || liveElsewhere.contains(id) }

    private func indexBuddies() {
        byId = Dictionary(buddies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let t = byId.mapValues(\.title)
        if t != titleById { titleById = t }
    }

    /// One row's status object, so a row redraws only when its own buddy
    /// goes online, offline or busy.
    func presence(_ id: String) -> Presence {
        if let p = presences[id] { return p }
        let p = Presence()
        update(p, id)
        presences[id] = p
        return p
    }

    private func syncPresence() {
        for (id, p) in presences { update(p, id) }
    }

    private func update(_ p: Presence, _ id: String) {
        let inSIM = online.contains(id)
        let elsewhere = liveElsewhere.contains(id) && !inSIM
        let isBusy = busy.contains(id)
        if p.inSIM != inSIM { p.inSIM = inSIM }
        if p.elsewhere != elsewhere { p.elsewhere = elsewhere }
        if p.busy != isBusy { p.busy = isBusy }
    }

    private func regroup() {
        var m: [String: [Buddy]] = [:]
        for b in buddies { m[groups.group(of: b.id), default: []].append(b) }
        for (g, list) in m {
            m[g] = list.sorted { a, b in
                let ao = isOnline(a.id), bo = isOnline(b.id)
                return ao != bo ? ao : a.modified > b.modified
            }
        }
        if m != members { members = m }
    }

    private func applyTitles(_ list: [Buddy]) -> [Buddy] {
        list.map { b in
            var b = b
            b.title = titles[b.id] ?? b.baseTitle
            return b
        }
    }

    func hasTitle(_ sessionId: String) -> Bool { titles[sessionId] != nil }

    /// Stores a buddy's generated title.
    func setTitle(_ sessionId: String, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        titles[sessionId] = t.isEmpty ? nil : String(t.prefix(80))
        Titles.save(titles)
        let titled = applyTitles(buddies)   // avoids a disk scan on the main thread
        if titled != buddies { buddies = titled }
    }

    // MARK: Groups

    /// Has the agent sort buddies that aren't in a group yet, 80 at a time.
    func autoSort() {
        guard !sorting else { return }
        let todo = buddies.filter {
            groups.assign[$0.id] == nil && !sortAttempted.contains($0.id) && !pendingTitle.contains($0.id)
        }
        guard !todo.isEmpty else { return }
        let batch = Array(todo.prefix(80))
        sortAttempted.formUnion(batch.map(\.id))
        sorting = true
        let existing = groups.groups
        Task {
            let result = await GroupSorter.sort(batch, existing: existing)
            Log.info("sorted \(result.count)/\(batch.count) buddies")
            var gs = self.groups
            for (id, g) in result where gs.assign[id] == nil {
                gs.ensure(g)
                gs.assign[id] = g
            }
            self.groups = gs
            gs.save()
            self.sorting = false
            if !result.isEmpty { self.autoSort() }
        }
    }

    /// Clears the agent's sorting (not hand-moved buddies) and sorts again.
    func resortAll() {
        var gs = groups
        gs.assign = gs.assign.filter { gs.manual.contains($0.key) }
        let used = Set(gs.assign.values)
        gs.groups = gs.groups.filter { $0 == GroupStore.fallback || used.contains($0) }
        commit(gs)
        sortAttempted = []
        autoSort()
    }

    /// Publishes a changed group store once and saves it.
    private func commit(_ gs: GroupStore) {
        groups = gs
        gs.save()
    }

    /// Moves a buddy by hand; manual placements survive re-sorting.
    func move(_ id: String, to group: String) {
        guard byId[id] != nil else { return }   // drops may carry arbitrary text
        var gs = groups
        gs.ensure(group)
        gs.assign[id] = group
        gs.manual.insert(id)
        commit(gs)
    }

    func addGroup(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        var gs = groups
        gs.ensure(n)
        commit(gs)
    }

    func renameGroup(_ old: String, to new: String) {
        let n = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != old, old != GroupStore.fallback else { return }
        var gs = groups
        if let i = gs.groups.firstIndex(of: old) {
            if gs.groups.contains(n) { gs.groups.remove(at: i) } else { gs.groups[i] = n }
        }
        for (id, g) in gs.assign where g == old { gs.assign[id] = n }
        commit(gs)
    }

    /// Deletes a group; its buddies go back to Buddies.
    func deleteGroup(_ name: String) {
        guard name != GroupStore.fallback else { return }
        var gs = groups
        gs.groups.removeAll { $0 == name }
        for (id, g) in gs.assign where g == name {
            gs.assign[id] = GroupStore.fallback
            gs.manual.insert(id)
        }
        commit(gs)
    }

    func moveGroup(_ name: String, by offset: Int) {
        var gs = groups
        guard let i = gs.groups.firstIndex(of: name) else { return }
        let j = i + offset
        guard j >= 0, j < gs.groups.count else { return }
        gs.groups.swapAt(i, j)
        commit(gs)
    }

    /// Live agent sessions from the CLI's registry ~/.claude/sessions/<pid>.json,
    /// keeping only entries whose process is still alive. Orphaned chat
    /// processes from a previous SIM run are terminated and omitted, since a
    /// session counted as running elsewhere is read-only here.
    nonisolated static func readLiveRegistry() -> [(sessionId: String, pid: Int32)] {
        let dir = Paths.agentHome.appendingPathComponent("sessions")
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        var out: [(String, Int32)] = []
        for f in files where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let sid = obj["sessionId"] as? String,
                  let pid = (obj["pid"] as? NSNumber)?.int32Value else { continue }
            guard kill(pid, 0) == 0 || errno == EPERM else { continue }
            if AgentLink.isLeftoverSIMChat(pid) {
                kill(pid, SIGTERM)
                Log.info("stopped leftover SIM chat \(sid) (pid \(pid))")
                continue
            }
            out.append((sid, pid))
        }
        return out
    }

    /// True when the session is running outside SIM right now (fresh check).
    func runningElsewhere(_ sessionId: String) -> Bool {
        AppState.readLiveRegistry().contains { $0.sessionId == sessionId && !AgentLink.ownPids.contains($0.pid) }
    }

    /// Chats being summarized before they're deleted.
    private(set) var summarizing: Set<String> = []

    /// Saves a summary of the chat to its project's memory, then moves it to
    /// the Trash. Nothing is deleted if the summary fails.
    func deleteWithSummary(_ b: Buddy) async -> String? {
        if runningElsewhere(b.id) {
            return "\"\(b.title)\" is running in another window (like a terminal). Quit it there first."
        }
        guard !summarizing.contains(b.id) else { return nil }
        summarizing.insert(b.id)
        defer { summarizing.remove(b.id) }
        if let problem = await Farewell.save(b) { return problem }
        return delete(b, permanently: false)
    }

    /// Deletes a session's transcript and its side folder (tool outputs,
    /// helper-agent transcripts), closing its IM window first. Goes to the
    /// Trash unless `permanently`. Returns an error message, or nil.
    @discardableResult
    func delete(_ b: Buddy, permanently: Bool = false) -> String? {
        if runningElsewhere(b.id) {
            return "\"\(b.title)\" is running in another window (like a terminal). Quit it there first."
        }
        windows[b.id]?.window?.performClose(nil)
        let fm = FileManager.default
        let helpers = b.path.deletingPathExtension()   // <dir>/<session>/
        var failed: [String] = []
        for url in [b.path, helpers] where fm.fileExists(atPath: url.path) {
            do {
                if permanently { try fm.removeItem(at: url) }
                else { try fm.trashItem(at: url, resultingItemURL: nil) }
            } catch {
                Log.info("delete failed \(url.path): \(error)")
                failed.append(url.lastPathComponent)
            }
        }
        if fm.fileExists(atPath: b.path.path) {
            return "Couldn't delete \"\(b.title)\"."   // transcript still there: keep the buddy
        }
        titles[b.id] = nil
        Titles.save(titles)
        var gs = groups
        gs.assign[b.id] = nil
        gs.manual.remove(b.id)
        commit(gs)
        buddies.removeAll { $0.id == b.id }
        Log.info("deleted \(b.id) permanently=\(permanently)")
        return failed.isEmpty ? nil : "Deleted, but some of its files couldn't be removed."
    }

    /// Puts a new IM window beside the Buddy List, cascading.
    func place(_ w: NSWindow) {
        guard let list = buddyWindow, list.isVisible,
              let screen = list.screen ?? NSScreen.main else { return }
        let vis = screen.visibleFrame
        let k = CGFloat(windows.values.filter { $0.window != nil && $0.window !== w }.count % 8)
        var f = w.frame
        f.origin.x = list.frame.maxX + 12 + 24 * k
        if f.maxX > vis.maxX { f.origin.x = list.frame.minX - 12 - f.width - 24 * k }
        f.origin.x = max(vis.minX, min(f.origin.x, vis.maxX - f.width))
        f.origin.y = list.frame.maxY - f.height - 24 * k
        f.origin.y = max(vis.minY, min(f.origin.y, vis.maxY - f.height))
        w.setFrame(f, display: true)
    }

    func register(_ sessionId: String, window: NSWindow?) {
        if !online.contains(sessionId) { online.insert(sessionId) }
        if let window { windows[sessionId] = WeakWindow(window: window) }
        refresh()
    }

    func unregister(_ sessionId: String) {
        if online.contains(sessionId) { online.remove(sessionId) }
        if busy.contains(sessionId) { busy.remove(sessionId) }
        windows[sessionId] = nil
    }

    func setBusy(_ sessionId: String, _ on: Bool) {
        guard busy.contains(sessionId) != on else { return }
        if on { busy.insert(sessionId) } else { busy.remove(sessionId) }
    }

    /// Brings an open IM window forward; false if the buddy isn't open.
    func focus(_ sessionId: String) -> Bool {
        guard let w = windows[sessionId]?.window else { return false }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate()
        return true
    }
}
