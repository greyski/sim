import AppKit
import Observation
import Foundation

/// App-wide state behind the Buddy List: saved sessions, their groups and
/// titles, and which are open, busy, or running elsewhere.
///
/// Observed properties notify on every write, so each is assigned only when
/// its value changes; derived state is rebuilt in `didSet`, not in view bodies.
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
    /// Sessions running outside SIM (a terminal, another app): read-only here.
    private(set) var liveElsewhere: Set<String> = [] { didSet { regroup(); syncPresence() } }
    /// Buddies per group, online ones first, then most recent.
    private(set) var members: [String: [Buddy]] = [:]
    /// Observed (unlike `byId`) so IM window titles follow renames.
    private(set) var titleById: [String: String] = [:]

    @ObservationIgnored private var byId: [String: Buddy] = [:]
    @ObservationIgnored private var presences: [String: Presence] = [:]
    @ObservationIgnored private var windows: [String: WeakWindow] = [:]
    @ObservationIgnored private var titles = Titles.load()
    @ObservationIgnored weak var buddyWindow: NSWindow?
    /// Set by the Buddy List, which can open scenes.
    @ObservationIgnored var openConnections: (() -> Void)?
    @ObservationIgnored var openProfile: (() -> Void)?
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

    /// Watches the CLI's session registry so liveness updates between scans.
    private func watchRegistry() {
        let fd = open(Paths.sessions.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        src.setEventHandler { MainActor.assumeIsolated { AppState.shared.refreshLive() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        registryWatch = src
    }

    /// Cheap: re-reads the live registry only, not the transcripts.
    func refreshLive() {
        let elsewhere = Set(AppState.foreignSessions(AppState.readLiveRegistry()).map(\.sessionId))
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
            let folder = list.isEmpty ? SessionIndex.folderState() : "ok"
            await MainActor.run {
                let s = AppState.shared
                if s.reportedChats == nil || (s.reportedChats == 0) != list.isEmpty {
                    Events.record("chats.found", ["count": String(list.count), "folder": folder])
                }
                s.reportedChats = list.count
                let elsewhere = Set(AppState.foreignSessions(live).map(\.sessionId))
                if elsewhere != s.liveElsewhere { s.liveElsewhere = elsewhere }
                let titled = s.applyTitles(list)
                if titled != s.buddies { s.buddies = titled }
                s.scanning = false
                s.reopenChats()
            }
        }
    }

    func buddy(_ id: String) -> Buddy? { byId[id] }

    func isOnline(_ id: String) -> Bool { online.contains(id) || liveElsewhere.contains(id) }

    private func indexBuddies() {
        byId = Dictionary(buddies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let t = byId.mapValues(\.title)
        if t != titleById { titleById = t }
    }

    /// Per-row status object, so a row redraws only when its own buddy changes.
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
        let pace = paces[id] ?? Pace.normal
        if p.pace != pace { p.pace = pace }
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

    func setTitle(_ sessionId: String, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        titles[sessionId] = t.isEmpty ? nil : String(t.prefix(80))
        Titles.save(titles)
        let titled = applyTitles(buddies)   // avoids a disk scan on the main thread
        if titled != buddies { buddies = titled }
    }

    // MARK: Groups

    private func commit(_ gs: GroupStore) {
        groups = gs
        gs.save()
    }

    func move(_ id: String, to group: String) {
        guard byId[id] != nil else { return }   // drops may carry arbitrary text
        assign(id, to: group)
    }

    /// Files a chat in `group`, even one too new to be listed yet.
    func assign(_ id: String, to group: String) {
        var gs = groups
        gs.ensure(group)
        gs.assign[id] = group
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

    typealias LiveSession = (sessionId: String, pid: Int32, idle: Bool)

    /// Live sessions from the CLI's registry. Leftover chat processes from a
    /// previous SIM run are killed, or their sessions would be read-only here.
    nonisolated static func readLiveRegistry() -> [LiveSession] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: Paths.sessions, includingPropertiesForKeys: nil) else { return [] }
        var out: [LiveSession] = []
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
            out.append((sid, pid, obj["status"] as? String == "idle"))
        }
        return out
    }

    /// Live sessions whose process isn't one of SIM's own chats.
    private static func foreignSessions(_ live: [LiveSession]) -> [LiveSession] {
        live.filter { !AgentLink.ownPids.contains($0.pid) }
    }

    /// The session's process when it's running outside SIM, and whether it's idle.
    func elsewhereSession(_ sessionId: String) -> (pid: Int32, idle: Bool)? {
        AppState.foreignSessions(AppState.readLiveRegistry())
            .first { $0.sessionId == sessionId }
            .map { ($0.pid, $0.idle) }
    }

    /// Reads the registry fresh rather than trusting `liveElsewhere`.
    func runningElsewhere(_ sessionId: String) -> Bool { elsewhereSession(sessionId) != nil }

    /// Why `b` can't be changed here, or nil. `fresh` reads the registry; the
    /// cached `liveElsewhere` is enough for a quick check in the UI.
    func elsewhereProblem(_ b: Buddy, fresh: Bool = true) -> String? {
        guard fresh ? runningElsewhere(b.id) : liveElsewhere.contains(b.id) else { return nil }
        return "\"\(b.title)\" is running in another window (like a terminal). Quit it there first."
    }

    /// Chats being summarized before they're deleted.
    private(set) var summarizing: Set<String> = []

    /// Saves a summary to the project's memory, then trashes the chat.
    /// Nothing is deleted if the summary fails.
    func deleteWithSummary(_ b: Buddy) async -> String? {
        if let problem = elsewhereProblem(b) { return problem }
        guard !summarizing.contains(b.id) else { return nil }
        summarizing.insert(b.id)
        defer { summarizing.remove(b.id) }
        if let problem = await Farewell.save(b) { return problem }
        return delete(b, permanently: false)
    }

    /// Deletes the transcript and its side folder of tool outputs and helper
    /// transcripts. Returns an error message, or nil.
    @discardableResult
    func delete(_ b: Buddy, permanently: Bool = false) -> String? {
        if let problem = elsewhereProblem(b) { return problem }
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
        if !openChats.contains(sessionId) { openChats.append(sessionId) }
        refresh()
    }

    func unregister(_ sessionId: String) {
        if online.contains(sessionId) { online.remove(sessionId) }
        if busy.contains(sessionId) { busy.remove(sessionId) }
        windows[sessionId] = nil
        if !quitting { openChats.removeAll { $0 == sessionId } }
    }

    // MARK: Reopening chats

    /// Chats open in SIM, saved as they open and close rather than at quit,
    /// because a killed or crashed app gets no quit callback.
    @ObservationIgnored private(set) var openChats: [String] =
        Paths.defaults.stringArray(forKey: AppState.openChatsKey) ?? [] {
        didSet { Paths.defaults.set(openChats, forKey: AppState.openChatsKey) }
    }
    nonisolated static let openChatsKey = "openChats"

    /// Set on quit so the windows closing on the way out stay on the list.
    @ObservationIgnored var quitting = false
    @ObservationIgnored private var reopened = false

    /// Launch argument for starting without coming forward, so a restart
    /// doesn't take the keyboard from whatever app is in use.
    nonisolated static let quietArgument = "--background"
    nonisolated static let startsQuietly = ProcessInfo.processInfo.arguments.contains(quietArgument)
    /// True for the first moments of a quiet start, while last run's windows reopen.
    @ObservationIgnored var settling = AppState.startsQuietly
    /// The chat count last sent as an event; nil before the first scan.
    @ObservationIgnored fileprivate var reportedChats: Int?

    /// Reopens last run's chats, once, after the first scan so each window
    /// finds its buddy (title, folder, history).
    private func reopenChats() {
        guard !reopened, Paths.sandbox == nil else { return }
        reopened = true
        let ids = openChats.filter { byId[$0] != nil }
        openChats = ids
        Log.info("reopening \(ids.count) chats")
        Events.record("chats.reopen", ["count": String(ids.count)])
        for id in ids where !online.contains(id) { IMWindows.show(IMRef(key: id)) }
    }

    /// Each busy buddy's `Pace`; missing means normal.
    private(set) var paces: [String: Double] = [:] { didSet { syncPresence() } }

    func setPace(_ sessionId: String, _ pace: Double) {
        if paces[sessionId] ?? Pace.normal != pace { paces[sessionId] = pace == Pace.normal ? nil : pace }
    }

    func setBusy(_ sessionId: String, _ on: Bool) {
        guard busy.contains(sessionId) != on else { return }
        if on { busy.insert(sessionId) } else { busy.remove(sessionId) }
    }

    /// False if the buddy isn't open.
    func focus(_ sessionId: String) -> Bool {
        guard let w = windows[sessionId]?.window else { return false }
        w.makeKeyAndOrderFront(nil)
        Log.info("app: bringing SIM forward to show an open chat")
        NSApp.activate()
        return true
    }
}
