import AppKit
import Observation
import Foundation

/// Identifies what an IM window shows. `key` is either a saved session id or
/// `"new:<number>:<uuid>"` for a chat that has no session yet; the number is
/// the provisional "Buddy #n" label shown until the chat is titled.
struct IMRef: Codable, Hashable {
    var key: String
    var sessionId: String? { key.hasPrefix("new:") ? nil : key }
    /// For a new chat, its buddy number ("Buddy #23") until the agent names it.
    var number: Int? { key.hasPrefix("new:") ? Int(key.split(separator: ":")[1]) : nil }

    /// A new chat, numbered after the existing sessions.
    @MainActor static func fresh() -> IMRef {
        let s = AppState.shared
        s.newChats += 1
        return IMRef(key: "new:\(s.buddies.count + s.newChats):" + UUID().uuidString)
    }
}

/// One IM window's conversation: its lines, busy state, title and screen
/// name, backed by a single `AgentLink` process.
///
/// - `init` is cheap because SwiftUI may construct it more than once; saved
///   history is parsed off the main thread in `load()`.
/// - A new chat has no session id until the agent reports one; then it registers
///   with `AppState`, keeps its tint and screen name under that id, and gets a
///   generated title after the first reply.
/// - Sending while the agent is replying interrupts the current turn, like
///   messaging a buddy mid-sentence: the agent answers the new message, then
///   carries on. Each interrupted turn's `finished` event is swallowed.
/// - Attached files are listed by path in the message text (so they appear in
///   the transcript and the agent can open them); images are also sent inline.
/// - The window is positioned by its owner before it is shown and is never
///   restored at launch; chats reopen from the Buddy List.
@MainActor
@Observable
final class Chat {
    private(set) var lines: [ChatLine] = [] { didSet { markAnswered() } }
    private(set) var busy = false
    var title: String
    private(set) var sessionId: String?
    /// Choice questions the person has since replied to.
    private(set) var answered: Set<UUID> = []
    let cwd: URL

    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored private var link: AgentLink!
    /// The opening message of a chat started in this window, until titled.
    @ObservationIgnored private var firstPrompt: String?
    @ObservationIgnored private var historyPath: URL?
    /// The agent's screen name in this chat; a default until one is made.
    /// The name shown until a screen name is made.
    static let defaultScreenName = "Buddy"
    var screenName: String = Chat.defaultScreenName {
        didSet {
            if screenName != oldValue, screenName != Chat.defaultScreenName, link?.isRunning == true { link.rename(screenName) }
        }
    }
    /// True while a new chat's screen name is being generated; the reply is
    /// held (a few seconds at most) so it never appears under the default name first.
    private(set) var naming = false
    /// What each running background helper is doing. Helpers outlive the
    /// turn that started them but not the agent process.
    /// Any background task, helper or shell. The CLI's interrupt stops them
    /// all, so a mid-reply message doesn't interrupt while one runs.
    @ObservationIgnored private var backgroundTasks = 0
    private(set) var helpers: [String] = [] {
        didSet { AppState.shared.helpersRunning[ObjectIdentifier(self)] = helpers.isEmpty ? nil : helpers.count }
    }
    /// Interrupted turns whose `finished` event is still to come.
    @ObservationIgnored private var interrupting = 0
    /// Count of sent messages, so the transcript can scroll to the latest.
    var sent = 0
    /// Reading the saved history.
    private(set) var loading = false
    /// Spinner word for the current reply ("Befuddling").
    var verb = "Thinking"
    /// This chat's color for the agent's screen name.
    @ObservationIgnored let tint: Tint
    /// Started in this window (not reopened from the Buddy List).
    let isNew: Bool

    init(ref: IMRef) {
        sessionId = ref.sessionId
        isNew = ref.sessionId == nil
        let b = ref.sessionId.flatMap { AppState.shared.buddy($0) }
        title = b?.title ?? "Buddy #\(ref.number ?? 1)"
        cwd = Chat.workingFolder(b?.cwd)
        historyPath = b?.path
        tint = Tints.tint(for: ref.sessionId)
        screenName = ScreenNames.name(for: ref.sessionId) ?? Chat.defaultScreenName
        link = AgentLink { [weak self] in self?.handle($0) }
        Chat.all.add(self)
    }

    /// Every chat, weakly held, so app-wide connection changes reach them.
    @ObservationIgnored private static let all = NSHashTable<Chat>.weakObjects()

    /// Chats whose agent is running.
    static var running: [Chat] { all.allObjects.filter { $0.link.isRunning } }

    /// The open chat for a session, if there is one.
    static func live(_ sessionId: String) -> Chat? {
        all.allObjects.first { $0.sessionId == sessionId && $0.window != nil }
            ?? all.allObjects.first { $0.sessionId == sessionId }
    }

    /// True once saved history has loaded, so new lines land after it.
    var ready: Bool { historyPath == nil && !loading }

    /// Sends a control request to this chat's agent, if it's running.
    func request(_ request: [String: Any]) { if link.isRunning { link.request(request) } }

    #if DEBUG
    /// A chat frozen mid-conversation, for tests and previews. Starts no
    /// agent process and loads no history.
    static func fixture(_ ref: IMRef, lines: [ChatLine], screenName: String,
                        busy: Bool = false, verb: String = "Thinking", helpers: [String] = []) -> Chat {
        let c = Chat(ref: ref)
        c.historyPath = nil
        c.lines = lines
        c.screenName = screenName
        c.busy = busy
        c.verb = verb
        c.helpers = helpers
        return c
    }
    #endif

    /// Loads the saved history off the main thread (call from `.task`), then
    /// gives a saved chat without a screen name one based on its title.
    func load() async {
        guard let path = historyPath, lines.isEmpty else { return }
        historyPath = nil
        loading = true
        let t0 = Date()
        let history = await Task.detached(priority: .userInitiated) { [tint = tint.color] in Transcript.load(path, tint: tint) }.value
        Log.info("history: \(history.count) lines parsed in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        loading = false
        lines = history
        if let sid = sessionId, screenName == Chat.defaultScreenName, let t = AppState.shared.buddy(sid)?.title {
            if let n = await ScreenNames.make(for: sid, topic: t) { screenName = n }
        }
    }

    /// Marks choice questions followed by a reply from the person.
    private func markAnswered() {
        var set: Set<UUID> = []
        var sawReply = false
        for l in lines.reversed() {
            if l.kind == .me { sawReply = true }
            else if l.choices != nil, sawReply { set.insert(l.id) }
        }
        if set != answered { answered = set }
    }

    /// The session's own folder when it still exists; else ~/claude if
    /// present, else home.
    static func workingFolder(_ path: String?) -> URL {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if let path, fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
            return URL(fileURLWithPath: path)
        }
        let claudeDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("claude")
        if fm.fileExists(atPath: claudeDir.path, isDirectory: &isDir), isDir.boolValue { return claudeDir }
        return fm.homeDirectoryForCurrentUser
    }

    func attach(_ window: NSWindow) {
        // Every time: the first report comes while the window is still being
        // made, and finishing it resets the title.
        window.title = IMTitle.text(self)
        guard self.window !== window else { return }
        self.window = window
        window.isRestorable = false
        Log.info("IM attached \(sessionId ?? "new")")
        NSApp.activate()
        if let sessionId { AppState.shared.register(sessionId, window: window) }
    }

    /// Sends a message, starting or resuming the agent as needed. With
    /// `display`, the transcript shows that as a system line instead of the text.
    func send(_ raw: String, files: [URL] = [], display: String? = nil) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !files.isEmpty else { return }
        if !files.isEmpty {
            let list = files.map { "- " + $0.path }.joined(separator: "\n")
            text = (text.isEmpty ? "" : text + "\n\n") + "Attached:\n" + list
        }
        if let sid = sessionId, !link.isRunning, AppState.shared.runningElsewhere(sid) {
            lines.append(ChatLine(kind: .error, text: "This chat is running in another window. Quit it there to chat here."))
            return
        }
        lines.append(display.map { ChatLine(kind: .system, text: $0) } ?? ChatLine(kind: .me, text: text))
        sent += 1
        if sessionId == nil && firstPrompt == nil {
            firstPrompt = MessageHTML.plain(text)
            title = Chat.provisionalTitle(MessageHTML.plain(text))
            if screenName == Chat.defaultScreenName { nameFromFirstMessage(MessageHTML.plain(text)) }
        }
        if let problem = startIfNeeded() {
            lines.append(ChatLine(kind: .error, text: problem))
            return
        }
        if busy && link.isRunning && backgroundTasks == 0 {
            interrupting += 1
            link.interrupt()
        }
        link.send(Chat.content(text, files: files))
        Log.info("sent \(text.count) chars to \(sessionId ?? "new")")
        setBusy(true)
    }

    /// Starts the agent when the window opens, so every open chat is live
    /// and reachable from the Claude app on the phone. Skipped when the chat
    /// is running in another window, and in the test sandbox.
    func connect() {
        guard Paths.sandbox == nil, !link.isRunning else { return }
        if let sid = sessionId, AppState.shared.runningElsewhere(sid) { return }
        if let problem = startIfNeeded() { Log.info("connect: \(problem)") }
    }

    /// Turns on Remote Control for this chat's session; a failure goes to `PhoneAccess`.
    func enableRemoteControl() {
        Task {
            if let why = await link.enableRemoteControl() { PhoneAccess.shared.report(why) }
        }
    }

    /// Starts or resumes the agent if it isn't running; returns why it couldn't.
    private func startIfNeeded() -> String? {
        guard !link.isRunning else { return nil }
        do {
            try link.start(cwd: cwd, resume: sessionId,
                           name: screenName == Chat.defaultScreenName ? nil : screenName)
            for name in ConnectionStore.shared.disabled {
                link.request(["subtype": "mcp_toggle", "serverName": name, "enabled": false])
            }
            enableRemoteControl()
            return nil
        } catch {
            return "Couldn't start the agent: \(error.localizedDescription)"
        }
    }

    /// The message for the agent: plain text, plus image blocks for attached
    /// pictures (up to 5 MB each) so the agent sees them directly.
    static func content(_ text: String, files: [URL]) -> Any {
        let kinds = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg",
                     "gif": "image/gif", "webp": "image/webp"]
        var blocks: [[String: Any]] = [["type": "text", "text": text]]
        for f in files {
            guard let mime = kinds[f.pathExtension.lowercased()],
                  let d = try? Data(contentsOf: f), d.count <= 5_000_000 else { continue }
            blocks.append(["type": "image",
                           "source": ["type": "base64", "media_type": mime, "data": d.base64EncodedString()]])
        }
        return blocks.count == 1 ? text : blocks
    }

    /// Stops the agent mid-reply. The next message picks the chat back up.
    func stop() {
        guard busy else { return }
        interrupting = 0
        link.stop()
        setBusy(false)
        lines.append(ChatLine(kind: .system, text: "stopped. Send a message to carry on."))
        connect()   // stay reachable from the phone
    }

    func close() {
        helpers = []
        backgroundTasks = 0
        Log.info("IM closed \(sessionId ?? "new")")
        link.stop()
        if let sessionId {
            AppState.shared.unregister(sessionId)
            if firstPrompt != nil { AppState.shared.pendingTitle.remove(sessionId) }
        }
    }

    /// The first words of the first message, as a stand-in title.
    static func provisionalTitle(_ text: String) -> String {
        let one = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let t = one.trimmingCharacters(in: .whitespaces)
        return t.count > 40 ? String(t.prefix(40)).trimmingCharacters(in: .whitespaces) + "…" : t
    }

    /// Generates the screen name from the first message, in parallel with
    /// the reply; kept under the session id once that is known.
    private func nameFromFirstMessage(_ prompt: String) {
        naming = true
        Task {   // never hold the reply longer than this
            try? await Task.sleep(for: .seconds(6))
            if self.naming { self.naming = false; Log.info("screen name: timed out") }
        }
        Task {
            let n = await ScreenNames.generate(topic: prompt)
            if let n, self.screenName == Chat.defaultScreenName {
                self.screenName = n
                if let sid = self.sessionId { ScreenNames.keep(n, for: sid) }
            }
            self.naming = false
        }
    }

    /// Gives a chat started here a short generated title, once.
    private func nameNewChat(reply: String?) {
        guard let prompt = firstPrompt, let sid = sessionId, !AppState.shared.hasTitle(sid) else { return }
        firstPrompt = nil
        AppState.shared.pendingTitle.insert(sid)
        Task {
            defer { AppState.shared.pendingTitle.remove(sid) }
            if let t = await Titles.generate(prompt: prompt, reply: reply ?? "") {
                AppState.shared.setTitle(sid, to: t)
                self.title = t
            }
            if self.screenName == Chat.defaultScreenName {
                let topic = "\(self.title)\n\(prompt.prefix(400))"
                if let n = await ScreenNames.make(for: sid, topic: topic) { self.screenName = n }
            } else {
                ScreenNames.keep(self.screenName, for: sid)
            }
        }
    }

    private func setBusy(_ on: Bool) {
        if on && !busy { verb = SpinnerVerbs.random() }
        busy = on
        if let sessionId { AppState.shared.setBusy(sessionId, on) }
    }

    private func handle(_ e: AgentLink.Event) {
        switch e {
        case .started(let sid):
            Log.info("started \(sid)")
            if sessionId == nil {
                sessionId = sid
                Tints.keep(tint, for: sid)
                if screenName != Chat.defaultScreenName { ScreenNames.keep(screenName, for: sid) }
                AppState.shared.pendingTitle.insert(sid)
                AppState.shared.register(sid, window: window)
                AppState.shared.setBusy(sid, busy)
            }
        case .assistant(let obj):
            let new = Transcript.assistantLines(obj, tint: tint.color)
            lines += new
        case .finished(let isError, let text):
            if interrupting > 0 {
                interrupting -= 1
                return
            }
            setBusy(false)
            if isError {
                let t = text ?? "Something went wrong."
                lines.append(ChatLine(kind: .error, text: t))
                let low = t.lowercased()
                if low.contains("login") || low.contains("log in") || low.contains("auth") || low.contains("401") {
                    Auth.shared.reportAuthError()
                }
            }
            nameNewChat(reply: text)
        case .backgroundTasks(let agents, let total):
            backgroundTasks = total
            if agents != helpers { helpers = agents }
        case .taskFinished:
            setBusy(true)
        case .remoteMessage(let text):
            lines.append(ChatLine(kind: .me, text: text))
            sent += 1
            if sessionId == nil && firstPrompt == nil { firstPrompt = text }
            setBusy(true)
        case .exited(let status, let stderr):
            helpers = []
            backgroundTasks = 0
            interrupting = 0
            if busy || status != 0 {
                let detail = stderr.split(separator: "\n").suffix(3).joined(separator: " ")
                lines.append(ChatLine(kind: .error, text: "The agent quit unexpectedly (\(status)). \(detail)"))
            }
            setBusy(false)
        }
    }
}

