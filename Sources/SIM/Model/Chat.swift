import AppKit
import Observation
import Foundation

/// What an IM window shows: a saved session id, or `"new:<number>:<uuid>"`
/// for a chat with no session yet.
struct IMRef: Hashable {
    var key: String
    /// A new chat's agent; nil takes `Backends.forNewChat`. Saved chats use their own.
    var agent: BackendID?
    /// A new chat's folder; nil takes the new-chat folder. Saved chats use their own.
    var cwd: String? = nil
    var sessionId: String? { key.hasPrefix("new:") ? nil : key }
    /// The "Buddy #n" label of a new chat, until it's titled.
    var number: Int? { key.hasPrefix("new:") ? Int(key.split(separator: ":")[1]) : nil }

    @MainActor static func fresh(agent: BackendID? = nil, cwd: String? = nil) -> IMRef {
        let s = AppState.shared
        s.newChats += 1
        return IMRef(key: "new:\(s.buddies.count + s.newChats):" + UUID().uuidString, agent: agent, cwd: cwd)
    }
}

/// One IM window's conversation with one agent session. The agent is fixed for the chat's life.
///
/// `init` stays cheap because SwiftUI may build it more than once; history
/// is parsed later in `load()`.
@MainActor
@Observable
final class Chat {
    private(set) var lines: [ChatLine] = [] { didSet { markAnswered() } }
    private(set) var busy = false
    /// How fast this chat's busy motion runs, from how long the agent has been quiet.
    private(set) var motionPace = Pace.normal
    @ObservationIgnored private var lastOutput = Date()
    @ObservationIgnored private var pacer: Task<Void, Never>?
    /// Reply messages that came in together and are still waiting their turn.
    private(set) var pending: [ChatLine] = []
    var title: String
    private(set) var sessionId: String?
    /// Choice questions and split offers the person has since replied to.
    private(set) var answered: Set<UUID> = []
    let cwd: URL
    /// The Buddy List group a new chat joins once it has a session id.
    @ObservationIgnored var group: String?
    /// What a sandboxed chat would have sent its agent; agents never start there.
    @ObservationIgnored private(set) var delivered: [String] = []

    @ObservationIgnored weak var window: NSWindow?
    /// The agent this chat runs on; it never changes.
    let agent: any AgentBackend
    @ObservationIgnored private(set) var link: (any AgentSession)!
    /// Kept until the chat is titled.
    @ObservationIgnored private var firstPrompt: String?
    /// The emoji that came with the screen name, kept until the chat is titled.
    @ObservationIgnored private var nameEmoji: String?
    /// The saved chat to load, until it has loaded.
    @ObservationIgnored private var history: Buddy?
    static let defaultScreenName = "Buddy"
    var screenName: String = Chat.defaultScreenName {
        didSet {
            if screenName != oldValue, screenName != Chat.defaultScreenName, link?.isRunning == true { link.rename(screenName) }
        }
    }
    /// The reply is held (6 s at most) while a new chat's screen name is made,
    /// so it never shows under the default name.
    private(set) var naming = false
    /// Helpers and shells. The CLI's interrupt stops them all, so a mid-reply
    /// message doesn't interrupt while one runs.
    @ObservationIgnored private var backgroundTasks = 0 { didSet { reportBackground() } }
    /// What each running helper is doing.
    private(set) var helpers: [String] = [] {
        didSet {
            AppState.shared.helpersRunning[ObjectIdentifier(self)] = helpers.isEmpty ? nil : helpers.count
            reportBackground()
        }
    }
    /// Interrupted turns whose `finished` event is still to come.
    @ObservationIgnored private var interrupting = 0
    /// Mid-reply messages are triaged one at a time so they arrive in order.
    @ObservationIgnored private var triageQueue: Task<Void, Never>?
    /// Side answers the main agent hasn't been told about yet; they ride along
    /// with the next message.
    @ObservationIgnored private var sideNotes: [String] = []
    /// Side helpers answering right now.
    private(set) var sideAnswers = 0 { didSet { reportBackground() } }
    /// Work still going after the turn: helpers, background tasks or side answers.
    var workingInBackground: Bool { backgroundTasks > 0 || !helpers.isEmpty || sideAnswers > 0 }
    /// Bumped on each send so the transcript scrolls to the latest.
    var sent = 0
    /// The find bar is open; `findAsked` is bumped by each Find so it takes focus.
    var finding = false
    var findText = ""
    private(set) var findAsked = 0

    /// Opens the find bar, or focuses it again.
    func find() {
        finding = true
        findAsked += 1
    }
    private(set) var loading = false
    /// Spinner word for the current reply.
    var verb = "Thinking"
    /// The tint picked when the window opened, until the chat has a saved one.
    @ObservationIgnored private let firstTint: Tint
    var tint: Tint { sessionId.flatMap(Tints.saved) ?? firstTint }
    /// This chat's own model pick; nil follows the default. A new chat's pick
    /// is saved once it has a session id.
    private(set) var modelOverride: String?
    /// The alias the agent runs, or nil for the CLI's default.
    var model: String? { Models.resolved(modelOverride, on: agent.id) }
    /// The full model id the agent last reported running.
    private(set) var runningModel: String?
    /// What this chat last ran, or the CLI's default for a new one, until the agent reports.
    private(set) var lastModel: String?
    /// For the icon column: what's running, else what will run. Always something to click.
    var modelLabel: String {
        runningModel.map(agent.modelLabel(id:)) ?? model.map { Models.label($0, on: agent) }
            ?? lastModel.map(agent.modelLabel(id:))
            ?? "Default"
    }
    /// The model last announced, so each change shows once.
    @ObservationIgnored private var shownModel: String?
    /// Set when a live switch fails; the agent restarts on the next idle send.
    @ObservationIgnored private var restartForModel = false

    init(ref: IMRef) {
        sessionId = ref.sessionId
        let b = ref.sessionId.flatMap { AppState.shared.buddy($0) }
        title = b?.title ?? "Buddy #\(ref.number ?? 1)"
        cwd = Chat.workingFolder(b?.cwd ?? ref.cwd)
        history = b
        agent = Backends.get(b?.backend ?? ref.agent ?? Backends.forNewChat?.id ?? Backends.all[0].id)
        firstTint = Tints.tint(for: ref.sessionId)
        screenName = ScreenNames.name(for: ref.sessionId) ?? Chat.defaultScreenName
        modelOverride = Models.override(for: ref.sessionId)
        shownModel = model
        link = agent.session { [weak self] in self?.handle($0) }
        Chat.all.add(self)
    }

    /// Weakly held, so app-wide connection changes reach every chat.
    @ObservationIgnored private static let all = NSHashTable<Chat>.weakObjects()

    static var running: [Chat] { all.allObjects.filter { $0.link.isRunning } }

    /// Prefers the chat that has a window.
    static func live(_ sessionId: String) -> Chat? {
        all.allObjects.first { $0.sessionId == sessionId && $0.window != nil }
            ?? all.allObjects.first { $0.sessionId == sessionId }
    }

    /// Shows "is typing" while a reply runs and while its messages are still arriving.
    var typing: Bool { busy || !pending.isEmpty }

    /// The latest tool step while a reply is in progress, for the status bubble.
    var doing: String? {
        guard busy, let last = lines.last, last.kind == .step else { return nil }
        return last.text
    }

    /// True once saved history has loaded, so new lines land after it.
    var ready: Bool { history == nil && !loading }

    /// Nil goes back to the default.
    func setModel(_ alias: String?) {
        modelOverride = alias
        if let sessionId { Models.keep(alias, for: sessionId) }
        modelChanged()
    }

    static func defaultModelChanged(on agent: BackendID) {
        for c in all.allObjects where c.modelOverride == nil && c.agent.id == agent { c.modelChanged() }
    }

    /// A running agent switches in place and keeps the conversation; the
    /// switch takes effect from its next turn, so a reply in progress goes on.
    private func modelChanged() {
        let m = model
        guard !closed, m != shownModel else { return }
        shownModel = m
        runningModel = nil   // until the agent says what it moved to
        guard link.isRunning else { return }   // the next start passes it
        Task {
            switch await link.setModel(m) {
            case .switched(let running):
                if m == model { runningModel = running }
            case .needsRestart:
                restartForModel = true
            }
        }
    }

    #if DEBUG
    /// A frozen chat for tests and previews; starts no agent, loads no history.
    static func fixture(_ ref: IMRef, lines: [ChatLine], screenName: String,
                        busy: Bool = false, verb: String = "Thinking", helpers: [String] = [],
                        model: String? = nil) -> Chat {
        let c = Chat(ref: ref)
        c.runningModel = model
        c.history = nil
        c.lines = lines
        c.screenName = screenName
        c.busy = busy
        c.verb = verb
        c.helpers = helpers
        c.pace = 0
        return c
    }
    #endif

    /// Call from `.task`. Also names a saved chat that has no screen name yet.
    func load() async {
        await guessModel()
        guard let saved = history, lines.isEmpty else { return }
        history = nil
        loading = true
        let t0 = Date()
        let loaded = await Chat.read(saved)
        Log.info("history: \(loaded.count) lines parsed in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        loading = false
        lines = loaded
        if let sid = sessionId, screenName == Chat.defaultScreenName, let t = AppState.shared.buddy(sid)?.title {
            Task {
                guard let n = await ScreenNames.make(for: sid, topic: t, on: agent) else { return }
                self.adopt(n)
                self.pickIcon(for: sid, title: t)
            }
        }
    }

    /// A saved chat's lines, read off the main thread.
    static func read(_ b: Buddy) async -> [ChatLine] {
        let store = Backends.get(b.backend).history
        return await Task.detached(priority: .userInitiated) {
            ChatLine.merge(InvitedBuddies.reports(for: b.id), into: store.load(b))
        }.value
    }

    /// A line SIM adds from outside the agent, like an invited buddy's run report.
    /// A chat still loading picks it up from its history instead.
    func report(_ line: ChatLine) {
        guard ready, !closed else { return }
        post(line)
    }

    /// Fills `lastModel` so the model tag names a real model before the agent starts.
    private func guessModel() async {
        guard lastModel == nil else { return }
        let saved = history ?? sessionId.flatMap { AppState.shared.buddy($0) }
        let recent = AppState.shared.buddies.filter { $0.backend == agent.id }.max { $0.modified < $1.modified }
        let store = agent.history
        lastModel = await Task.detached(priority: .utility) {
            saved.flatMap(store.lastModel) ?? store.defaultModel(recent: recent)
        }.value
    }

    /// Marks choice questions and split offers followed by a reply from the
    /// person, or a message SIM sent for them.
    private func markAnswered() {
        var set: Set<UUID> = []
        var sawReply = false
        for l in lines.reversed() {
            if l.kind == .me || l.kind == .note { sawReply = true }
            else if l.choices != nil || l.split != nil, sawReply { set.insert(l.id) }
        }
        if set != answered { answered = set }
    }

    /// The agent's latest message, if the person hasn't replied to it yet.
    private var unanswered: ChatLine? {
        let all = lines + pending
        guard let i = all.lastIndex(where: { $0.kind == .agent }),
              !answered.contains(all[i].id),
              !all[(i + 1)...].contains(where: { $0.kind == .me || $0.kind == .note }) else { return nil }
        return all[i]
    }

    /// The question the agent's latest message asks, if the person hasn't replied yet.
    var openQuestion: String? {
        guard let l = unanswered else { return nil }
        if let c = l.choices { return c.question.isEmpty ? "Pick an option." : c.question }
        if let s = l.split { return "Start a new chat for \"\(s.topic)\"?" }
        return nil
    }

    /// Settings: YOLO Mode, where buddies' choice questions answer themselves with
    /// the recommended option.
    static let yoloKey = "yoloMode"
    static var yolo: Bool { Paths.defaults.bool(forKey: yoloKey) }

    /// In YOLO Mode, answers a choice question the turn ended on with its
    /// recommendation, once its messages have shown and there's been a beat to read them.
    private func yoloIfAsked() {
        guard Chat.yolo, unanswered?.choices != nil else { return }
        Task {
            while !pending.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            try? await Task.sleep(for: yoloBeat)
            guard Chat.yolo, !busy, !closed, let c = unanswered?.choices else { return }
            send(c.yoloReply, display: "YOLO: picked \(c.answer(picks: Set(c.recommended)))")
        }
    }

    /// How long YOLO Mode waits before answering; shorter in tests.
    @ObservationIgnored var yoloBeat: Duration = .seconds(2)

    /// Settings: the folder new chats start in; home when unset or gone.
    static let newChatFolderKey = "newChatFolder"

    /// The session's folder if it still exists, else the new-chat folder, else home.
    static func workingFolder(_ path: String?) -> URL {
        let fm = FileManager.default
        func isFolder(_ p: String) -> Bool {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue
        }
        if let path, isFolder(path) { return URL(fileURLWithPath: path) }
        if let start = Paths.defaults.string(forKey: newChatFolderKey), isFolder(start) { return URL(fileURLWithPath: start) }
        return fm.homeDirectoryForCurrentUser
    }

    func attach(_ window: NSWindow) {
        // Set every time: the first call comes mid-construction, which resets the title.
        window.title = IMTitle.text(self)
        guard self.window !== window else { return }
        self.window = window
        window.isRestorable = false
        Log.info("IM attached \(sessionId ?? "new")")
        if !AppState.shared.settling {
            Log.info("app: bringing SIM forward for a new chat window")
            NSApp.activate()
        }
        if let sessionId { AppState.shared.register(sessionId, window: window) }
    }

    /// A mid-reply message goes through `Triage`, which stops the turn, hands
    /// the message over at the agent's next step, or answers it on the side.
    /// `display` shows a short line in place of a message SIM wrote, which is
    /// handed over without triage. `topic` names a new chat instead of the text.
    /// `shown` replaces the text of your own line; the agent still gets the full message.
    func send(_ raw: String, files: [URL] = [], display: String? = nil, shown: String? = nil, topic: String? = nil) {
        guard !closed else { return }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !files.isEmpty else { return }
        if !files.isEmpty {
            let list = files.map { "- " + $0.path }.joined(separator: "\n")
            text = (text.isEmpty ? "" : text + "\n\n") + "Attached:\n" + list
        }
        if let sid = sessionId, !link.isRunning, AppState.shared.runningElsewhere(sid) {
            openElsewhere = true
            return
        }
        post(display.map { ChatLine(kind: .note, text: $0) } ?? ChatLine(kind: .me, text: shown ?? text))
        sent += 1
        if sessionId == nil && firstPrompt == nil {
            let plain = topic ?? MessageHTML.plain(text)
            firstPrompt = plain
            title = Chat.provisionalTitle(plain)
            if screenName == Chat.defaultScreenName { nameFromFirstMessage(plain) }
        }
        if busy && link.isRunning && display != nil {
            sendMidTurn(text, files: files)
            return
        }
        if busy && link.isRunning {
            let previous = triageQueue, context = triageContext()
            triageQueue = Task {
                await previous?.value
                await self.deliverMidReply(text, files: files, context: context)
            }
            return
        }
        deliver(text, files: files)
    }

    /// Sends to an idle agent, with any side answers it hasn't seen yet.
    private func deliver(_ text: String, files: [URL]) {
        if Paths.sandbox != nil {
            delivered.append(text)
            return
        }
        // Background work would die with the process, so the restart waits for it.
        if restartForModel, sessionId != nil, backgroundTasks == 0 { link.stop() }
        if let problem = startIfNeeded() {
            post(ChatLine(kind: .error, text: problem))
            return
        }
        let notes = sideNotes.joined(separator: "\n\n")
        sideNotes = []
        link.send(AgentInput(notes.isEmpty ? text : notes + "\n\n" + text, files: files))
        Log.info("sent \(text.count) chars to \(sessionId ?? "new")")
        setBusy(true)
    }

    /// Routes a message that arrived while the agent was working.
    private func deliverMidReply(_ text: String, files: [URL], context: String) async {
        let plain = MessageHTML.plain(text)
        let route = await Triage.route(plain, context: context,
                                       canInterrupt: backgroundTasks == 0 && agent.can(.interrupt),
                                       canSide: sessionId != nil && files.isEmpty && agent.can(.sideAnswers),
                                       on: agent) ?? .fold
        guard !closed else { return }
        guard busy, link.isRunning else { return deliver(text, files: files) }   // the turn ended meanwhile
        Log.info("mid-reply message: \(route.rawValue)")
        switch route {
        case .interrupt where backgroundTasks == 0 && agent.can(.interrupt):
            interrupting += 1
            link.interrupt()
            link.send(AgentInput(text, files: files))
        case .side where agent.can(.sideAnswers):
            Task { await self.answerOnSide(plain, original: text) }
        default:
            sendMidTurn(text, files: files)
        }
    }

    /// Messages for an agent that can't take one mid-turn, sent when the turn ends.
    @ObservationIgnored private var heldForTurn: [(text: String, files: [URL])] = []

    /// Hands a message to a working agent, or holds it until the turn ends if it can't take one.
    private func sendMidTurn(_ text: String, files: [URL]) {
        if agent.can(.steer) { link.send(AgentInput(text, files: files)) }
        else { heldForTurn.append((text, files)) }
    }

    private func deliverHeld() {
        guard !heldForTurn.isEmpty else { return }
        let held = heldForTurn
        heldForTurn = []
        deliver(held.map(\.text).joined(separator: "\n\n"), files: held.flatMap(\.files))
    }

    /// A fork of the conversation answers now; the main agent hears about it
    /// at its next step. Falls back to handing the message over.
    private func answerOnSide(_ plain: String, original: String) async {
        guard let sid = sessionId else { return }
        sideAnswers += 1
        let answer = await Triage.side(plain, sessionId: sid, cwd: cwd, on: agent)
        sideAnswers -= 1
        guard !closed else { return }
        guard let answer else {
            Log.info("side answer failed; handing the message over")
            if busy && link.isRunning { sendMidTurn(original, files: []) } else { deliver(original, files: []) }
            return
        }
        receive([ChatLine(kind: .agent, text: answer)])
        let note = Triage.note(asked: plain, answered: answer)
        if busy && link.isRunning { link.send(AgentInput(note)) } else { sideNotes.append(note) }
    }

    /// What the agent is doing, for triage: the request it's on and its latest
    /// output. Call right after the new message is added.
    private func triageContext() -> String {
        let earlier = lines.dropLast()
        let request = earlier.last { $0.kind == .me }.map { MessageHTML.plain($0.text) } ?? "(unknown)"
        let recent = earlier.suffix(8).filter { $0.kind == .agent || $0.kind == .step }
            .map { "- " + String($0.text.prefix(300)) }
        let helpers = helpers.isEmpty ? "none" : helpers.joined(separator: "; ")
        return "The agent is working on:\n\(String(request.prefix(1500)))\n\n"
            + "Its latest activity (newest last):\n\(recent.isEmpty ? "(none yet)" : recent.joined(separator: "\n"))\n\n"
            + "Background helpers running: \(helpers)"
    }

    /// Starts the agent when the window opens so every open chat is reachable
    /// from the phone.
    func connect() {
        guard Paths.sandbox == nil, !closed, !link.isRunning else { return }
        if let sid = sessionId, AppState.shared.runningElsewhere(sid) {
            openElsewhere = true
            return
        }
        openElsewhere = false
        if let problem = startIfNeeded() { Log.info("connect: \(problem)") }
    }

    @ObservationIgnored private var closed = false

    /// True while this chat is open in another app, such as a terminal.
    private(set) var openElsewhere = false

    /// Stops the chat in the terminal, once it's idle, and carries it on here.
    /// Returns why it couldn't.
    func moveHere() async -> String? {
        guard let sid = sessionId else { return nil }
        guard let other = AppState.shared.elsewhereSession(sid) else {
            connect()
            return nil
        }
        guard other.idle else { return "It's still working there. Try again when it's done." }
        kill(other.pid, SIGTERM)
        // Wait for it to exit so two apps never write the same chat.
        for _ in 0..<50 where kill(other.pid, 0) == 0 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard kill(other.pid, 0) != 0 else { return "It didn't stop there. Quit it in that window instead." }
        Log.info("moved \(sid) here from pid \(other.pid)")
        if let b = AppState.shared.buddy(sid) {   // it may have moved on since this window loaded
            flush()
            lines = await Chat.read(b)
        }
        connect()
        return nil
    }

    /// Best effort: a failure is only logged.
    func enableRemoteControl() {
        guard agent.can(.remoteControl) else { return }
        Task {
            if let why = await link.enableRemoteControl() { Log.info("remote control (\(agent.name)): \(why)") }
        }
    }

    /// Returns why the agent couldn't start, or nil.
    private func startIfNeeded() -> String? {
        guard !link.isRunning else { return nil }
        do {
            try link.start(SessionStart(cwd: cwd, resume: agent.can(.resume) ? sessionId : nil,
                                        name: screenName == Chat.defaultScreenName ? nil : screenName, model: model))
            restartForModel = false
            ConnectionStore.shared.applyDisabled(to: link, agent: agent.id)
            enableRemoteControl()
            return nil
        } catch {
            Events.record("chat.start_failed", ["reason": "\(error)", "resumed": String(sessionId != nil), "agent": agent.id.rawValue])
            return "Couldn't start the agent: \(error.localizedDescription)"
        }
    }

    func stop() {
        flush()
        guard busy else { return }
        interrupting = 0
        link.stop()
        setBusy(false)
        connect()   // stay reachable from the phone
    }

    func close() {
        closed = true
        flush()
        helpers = []
        backgroundTasks = 0
        Log.info("IM closed \(sessionId ?? "new")")
        link.stop()
        setBusy(false)
        if let sessionId {
            AppState.shared.unregister(sessionId)
        }
    }

    static func provisionalTitle(_ text: String) -> String {
        let one = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let t = one.trimmingCharacters(in: .whitespaces)
        return t.count > 40 ? String(t.prefix(40)).trimmingCharacters(in: .whitespaces) + "…" : t
    }

    /// Runs alongside the reply.
    private func nameFromFirstMessage(_ prompt: String) {
        naming = true
        Task {   // never hold the reply longer than this
            try? await Task.sleep(for: .seconds(6))
            if self.naming { self.naming = false; Log.info("screen name: timed out") }
        }
        Task {
            if let n = await ScreenNames.ask(topic: prompt, on: self.agent), self.screenName == Chat.defaultScreenName {
                self.adopt(n)
                if let sid = self.sessionId { ScreenNames.keep(n.name, for: sid) }
            }
            self.naming = false
        }
    }

    private func adopt(_ n: ScreenNames.Named) {
        screenName = n.name
        nameEmoji = n.emoji
    }

    /// Fits the buddy icon to the screen name, once there is one.
    private func pickIcon(for sid: String, title: String) {
        guard screenName != Chat.defaultScreenName else { return }
        BuddyIcons.autoPick(for: sid, emoji: nameEmoji, title: title, name: screenName)
        nameEmoji = nil
    }

    /// Titles a chat started here, once, after its first reply.
    private func nameNewChat(reply: String?) {
        guard let prompt = firstPrompt, let sid = sessionId, !AppState.shared.hasTitle(sid) else { return }
        firstPrompt = nil
        Task {
            if let t = await Titles.generate(prompt: prompt, reply: reply ?? "", on: self.agent) {
                AppState.shared.setTitle(sid, to: t)
                self.title = t
            }
            if self.screenName == Chat.defaultScreenName {
                let topic = "\(self.title)\n\(prompt.prefix(400))"
                if let n = await ScreenNames.make(for: sid, topic: topic, on: self.agent) { self.adopt(n) }
            } else {
                ScreenNames.keep(self.screenName, for: sid)
            }
            self.pickIcon(for: sid, title: self.title)
        }
    }

    // MARK: Pacing

    /// Scales the pauses between messages; 0 shows everything at once.
    @ObservationIgnored var pace: Double = 1
    @ObservationIgnored private var lastShown: ContinuousClock.Instant?
    @ObservationIgnored private var pump: Task<Void, Never>?

    /// Seconds a message waits after the one before it: roughly the time to
    /// read that one and type this one. Steps don't wait.
    nonisolated static func pause(before line: ChatLine) -> Double {
        line.kind == .step ? 0 : pause(characters: line.text.count)
    }

    nonisolated static func pause(characters: Int) -> Double {
        min(max(0.45 + 0.012 * Double(characters), 0.6), 2.2)
    }

    /// Reply lines show one at a time with short pauses, like messages being
    /// typed. The first shows right away; later ones queue behind it.
    func receive(_ new: [ChatLine]) {
        for line in new {
            if pending.isEmpty && due(line) { show(line) } else { pending.append(line) }
        }
        if !pending.isEmpty && pump == nil { startPump() }
    }

    /// Shows everything still waiting, then `line`.
    private func post(_ line: ChatLine) {
        flush()
        ChatLine.add([line], to: &lines)
    }

    /// Shows every waiting message now, in order. The next reply starts fresh.
    func flush() {
        pump?.cancel()
        pump = nil
        if !pending.isEmpty {
            ChatLine.add(pending, to: &lines)
            pending = []
        }
        lastShown = nil
    }

    private func due(_ line: ChatLine) -> Bool {
        guard pace > 0, line.kind != .step, let lastShown else { return true }
        return ContinuousClock.now - lastShown >= wait(before: line)
    }

    private func wait(before line: ChatLine) -> Duration {
        .seconds(Chat.pause(before: line) * pace)
    }

    private func show(_ line: ChatLine) {
        ChatLine.add([line], to: &lines)
        if line.kind != .step { lastShown = .now }
    }

    private func startPump() {
        pump = Task { [weak self] in
            while let self, let next = self.pending.first {
                if let last = self.lastShown, next.kind != .step {
                    try? await Task.sleep(until: last + self.wait(before: next), clock: .continuous)
                }
                guard !Task.isCancelled else { return }
                self.pending.removeFirst()
                self.show(next)
            }
            self?.pump = nil
        }
    }

    private func setBusy(_ on: Bool) {
        if on && !busy { verb = SpinnerVerbs.random(for: agent.id) }
        busy = on
        if let sessionId { AppState.shared.setBusy(sessionId, on) }
        pacer?.cancel()
        pacer = nil
        if on {
            lastOutput = Date()
            pacer = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard let self else { return }
                    self.setPace(Pace.level(silence: Date().timeIntervalSince(self.lastOutput)))
                }
            }
        } else {
            setPace(Pace.normal)
            Task { self.deliverHeld() }
        }
    }

    /// The Buddy List shows the chat working while anything in it still runs.
    private func reportBackground() {
        if let sessionId { AppState.shared.setWorkingInBackground(sessionId, workingInBackground) }
    }

    private func setPace(_ p: Double) {
        guard motionPace != p else { return }
        motionPace = p
        if let sessionId { AppState.shared.setPace(sessionId, p) }
    }

    private func handle(_ e: AgentEvent) {
        switch e {
        case .output:
            lastOutput = Date()
        case .limits(let l):
            Usage.shared.update(l, for: agent.id)
        case .started(let sid, let id):
            Log.info("started \(sid)")
            if let id { runningModel = id }
            if sessionId == nil {
                sessionId = sid
                Tints.keep(firstTint, for: sid)
                if let modelOverride { Models.keep(modelOverride, for: sid) }
                if screenName != Chat.defaultScreenName { ScreenNames.keep(screenName, for: sid) }
                if let group { AppState.shared.assign(sid, to: group) }
                AppState.shared.register(sid, window: window)
                AppState.shared.setBusy(sid, busy)
                reportBackground()
            }
        case .items(let items):
            receive(Lines.lines(items))
        case .finished(let isError, let text, let authExpired):
            if interrupting > 0 {
                interrupting -= 1
                return
            }
            setBusy(false)
            if isError {
                let t = text ?? "Something went wrong."
                post(ChatLine(kind: .error, text: t))
                if authExpired { agent.auth.reportAuthError() }
            }
            nameNewChat(reply: text)
            yoloIfAsked()
        case .backgroundTasks(let agents, let total):
            backgroundTasks = total
            if agents != helpers { helpers = agents }
        case .taskFinished:
            setBusy(true)
        case .remoteMessage(let text):
            post(ChatLine(kind: .me, text: text))
            sent += 1
            if sessionId == nil && firstPrompt == nil { firstPrompt = text }
            setBusy(true)
        case .exited(let status, let stderr):
            helpers = []
            backgroundTasks = 0
            interrupting = 0
            flush()
            if busy || status != 0 {
                let detail = stderr.split(separator: "\n").suffix(3).joined(separator: " ")
                Events.record("chat.agent_quit", ["agent": agent.id.rawValue, "status": String(status), "busy": String(busy),
                                                   "resumed": String(sent == 0), "detail": detail])
                post(ChatLine(kind: .error, text: "The agent quit unexpectedly (\(status)). \(detail)"))
            }
            setBusy(false)
        }
    }
}

