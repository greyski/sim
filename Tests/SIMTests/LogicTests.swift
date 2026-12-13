import AppKit
import Testing
@testable import SIM

@Suite @MainActor struct MessageHTMLTests {
    init() { Sandbox.prepare() }

    @Test func plainTextIsNotEncoded() {
        let s = NSAttributedString(string: "hi", attributes: [.font: FormatController.baseFont])
        #expect(MessageHTML.encode(s) == nil)
    }

    /// System colors resolve per appearance, so they're never sent.
    @Test func systemColorsAreNeverEncoded() {
        let font = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 15), toHaveTrait: .boldFontMask)
        let s = NSAttributedString(string: "hi", attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let html = MessageHTML.encode(s)
        #expect(html?.contains("<B>") == true)
        #expect(html?.contains("COLOR") == false)
    }

    @Test func chosenColorRoundTrips() throws {
        let s = NSAttributedString(string: "red & <bold>", attributes: [
            .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)])
        let html = try #require(MessageHTML.encode(s))
        #expect(html.contains("COLOR=\"#FF0000\""))
        #expect(MessageHTML.plain(html) == "red & <bold>")
    }

    @Test func unformattedTextDecodesToNil() {
        #expect(MessageHTML.decode("just text") == nil)
        #expect(MessageHTML.plain("just text") == "just text")
    }
}

@Suite struct ScreenNameTests {
    init() { Sandbox.prepare() }

    @Test(arguments: ["PackLeader77", "abc", "Swift_Kid", "\"Quoted1\"", "Name.\nextra line"])
    func validNames(_ raw: String) { #expect(ScreenNames.valid(raw) != nil) }

    @Test(arguments: ["ab", "7Dogs", "has space", "WayTooLongScreenName", "émoji", ""])
    func invalidNames(_ raw: String) { #expect(ScreenNames.valid(raw) == nil) }

    @Test @MainActor func renameRejectsInvalidAndKeepsOldName() {
        let id = Sandbox.buddies[4].id
        #expect(ScreenNames.rename(id, to: "no good") == false)
        #expect(ScreenNames.name(for: id) == Sandbox.buddies[4].name)
    }
}

@Suite struct ChoicesTests {
    init() { Sandbox.prepare() }

    @Test func splitsTrailingBlock() throws {
        let text = "Pick one.\n\n```choices\nWhich color?\n- Red (Recommended)\n- Blue\n```"
        let (body, c) = Choices.split(text)
        let choices = try #require(c)
        #expect(body == "Pick one.")
        #expect(choices.question == "Which color?")
        #expect(choices.options == ["Red (Recommended)", "Blue"])
        #expect(Choices.answer(choices.options[0]) == "Red")
    }

    @Test func multipleBlockTicksAndJoins() throws {
        let text = "Which apply?\n\n```choices multiple\nPick toppings\n- Cheese (Recommended)\n- Olives\n- Basil\n```"
        let c = try #require(Choices.split(text).choices)
        #expect(c.multiple)
        #expect(c.question == "Pick toppings")
        #expect(c.options.count == 3)
        #expect(c.answer(picks: ["Basil", "Cheese (Recommended)"]) == "Cheese, Basil")
        #expect(Choices.split("```choices\nOne?\n- A\n- B\n```").choices?.multiple == false)
    }

    @Test func noBlockMeansNoChoices() {
        #expect(Choices.split("Plain reply").choices == nil)
        #expect(Choices.split("```choices\nNo options here\n```").choices == nil)
    }
}

/// Replays stream-json events through `AgentLink` to check helper tracking.
@Suite @MainActor struct HelperTrackingTests {
    init() { Sandbox.prepare() }

    private func replay(_ lines: [String]) -> [[String]] {
        var seen: [[String]] = []
        let link = AgentLink { if case .backgroundTasks(let agents, _) = $0 { seen.append(agents) } }
        link.consume(Data((lines.joined(separator: "\n") + "\n").utf8))
        return seen
    }

    @Test func countsHelpersAndDropsFinishedOnes() {
        let seen = replay([
            #"{"type":"system","subtype":"task_started","task_id":"a","task_type":"local_agent","description":"Check A"}"#,
            #"{"type":"system","subtype":"task_started","task_id":"b","task_type":"local_agent","description":"Check B"}"#,
            #"{"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"a","task_type":"local_agent"},{"task_id":"b","task_type":"local_agent"}]}"#,
            #"{"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"b","task_type":"local_agent"}]}"#,
            #"{"type":"system","subtype":"background_tasks_changed","tasks":[]}"#,
        ])
        #expect(seen == [["Check A", "Check B"], ["Check B"], []])
    }

    /// A helper that backgrounds its own work leaves the task list but is still running.
    @Test func helperStaysWhileItsChildRuns() {
        let seen = replay([
            #"{"type":"system","subtype":"task_started","task_id":"a","task_type":"local_agent","description":"Wait 30s"}"#,
            #"{"type":"system","subtype":"task_started","task_id":"s","parent_task_id":"a","task_type":"local_bash","description":"sleep 30"}"#,
            #"{"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"s","task_type":"local_bash"}]}"#,
        ])
        #expect(seen == [["Wait 30s"]])
    }

    /// A command the main reply backgrounds shows up until it finishes (event order as the CLI sends it).
    @Test func showsBackgroundCommands() {
        let seen = replay([
            #"{"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"x","task_type":"local_bash","description":"Run scan"}]}"#,
            #"{"type":"system","subtype":"task_started","task_id":"x","task_type":"local_bash","description":"Run scan","is_backgrounded":true}"#,
            #"{"type":"system","subtype":"task_notification","task_id":"x","status":"completed"}"#,
            #"{"type":"system","subtype":"background_tasks_changed","tasks":[]}"#,
        ])
        #expect(seen == [["Run scan"], []])
    }
}

@Suite struct SessionTitleTests {
    init() { Sandbox.prepare() }

    private func header(_ records: [String]) throws -> Buddy {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let lines = [#"{"type":"user","cwd":"/tmp","message":{"role":"user","content":"Hello"}}"#] + records
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        return try #require(SessionIndex.readHeader(url, modified: .now))
    }

    /// SIM names sessions after screen names; that name must not replace the buddy's title.
    @Test func sessionNameIsNotATitle() throws {
        let b = try header([
            #"{"type":"ai-title","aiTitle":"Fix the build script"}"#,
            #"{"type":"custom-title","customTitle":"ScriptGoblin"}"#,
            #"{"type":"agent-name","agentName":"ScriptGoblin"}"#,
        ])
        #expect(b.title == "Fix the build script")
    }

    @Test func personsOwnRenameStillWins() throws {
        let b = try header([
            #"{"type":"ai-title","aiTitle":"Fix the build script"}"#,
            #"{"type":"agent-name","agentName":"ScriptGoblin"}"#,
            #"{"type":"custom-title","customTitle":"Build fixes"}"#,
        ])
        #expect(b.title == "Build fixes")
    }
}

@Suite struct ConnectionTests {
    init() { Sandbox.prepare() }

    @Test func decodesStatusReply() throws {
        let json = Data(#"{"mcpServers":[{"name":"claude-in-chrome","status":"failed","error":"Extension not reachable","scope":"dynamic"},{"name":"docs","status":"connected","config":{"type":"x"}}]}"#.utf8)
        let list = try #require(MCPServer.list(from: json))
        #expect(list.map(\.name) == ["claude-in-chrome", "docs"])
        #expect(list[0].canReconnect && !list[0].isConnected && list[0].label == "Not connected")
        #expect(list[1].isConnected && !list[1].canReconnect)
    }

    @Test @MainActor func controlFailsWhenNotRunning() async {
        let link = AgentLink { _ in }
        guard case .failed = await link.control(["subtype": "mcp_status"]) else {
            Issue.record("expected a failure"); return
        }
    }
}

@Suite struct TableTests {
    init() { Sandbox.prepare() }

    private func cells(_ text: String) -> [TableCell: String] {
        let a = ChatLine.markdown(text)
        var out: [TableCell: String] = [:]
        for run in a.runs { if let c = run[TableCellAttribute.self] { out[c, default: ""] += String(a[run.range].characters) } }
        return out
    }

    @Test func pipeTableBecomesCells() {
        let c = cells("Intro\n\n| # | File |\n|---|:---:|\n| 1 | **a.swift** |\n| 2 | b \\| c |\n\nAfter")
        #expect(c.count == 6)
        #expect(c[TableCell(table: 0, row: 0, column: 1, columns: 2, header: true)] == "File\n")
        #expect(c[TableCell(table: 0, row: 1, column: 1, columns: 2, header: false)] == "a.swift\n")
        #expect(c[TableCell(table: 0, row: 2, column: 1, columns: 2, header: false)] == "b | c\n")
    }

    @Test func pipesWithoutSeparatorStayText() {
        #expect(cells("| not | a table |\njust text").isEmpty)
    }
}

/// A message's text view drops its selection when focus moves elsewhere.
@Suite @MainActor struct MessageSelectionTests {
    init() { Sandbox.prepare() }

    @Test func selectionClearsWhenFocusMoves() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let a = MessageText.FittingTextView(usingTextLayoutManager: false)
        let b = MessageText.FittingTextView(usingTextLayoutManager: false)
        for (i, tv) in [a, b].enumerated() {
            tv.frame = CGRect(x: 0, y: CGFloat(i) * 100, width: 300, height: 100)
            tv.isEditable = false
            tv.isSelectable = true
            tv.string = "Some message text"
            window.contentView?.addSubview(tv)
        }
        #expect(window.makeFirstResponder(a))
        a.setSelectedRange(NSRange(location: 0, length: 4))
        #expect(a.selectedRange().length == 4)
        #expect(window.makeFirstResponder(b))
        #expect(a.selectedRange().length == 0)
    }
}

/// Replayed user messages: our own are dropped, one typed on the phone becomes `remoteMessage`.
@Suite @MainActor struct RemoteMessageTests {
    init() { Sandbox.prepare() }

    @Test func dropsOwnEchoesAndPassesPhoneMessages() {
        var seen: [String] = []
        let link = AgentLink { if case .remoteMessage(let t) = $0 { seen.append(t) } }
        let mine = link.send("Hello from SIM")
        link.consume(Data(([
            #"{"type":"user","message":{"role":"user","content":"Hello from SIM"},"parent_tool_use_id":null,"uuid":"\#(mine)","isReplay":true}"#,
            #"{"type":"user","message":{"role":"user","content":[{"text":"Hello","type":"text"}]},"parent_tool_use_id":null,"uuid":"fceccfb2-9cfe-8b34-921d-8f9fe35fbaa9","isReplay":true,"origin":{"kind":"human"}}"#,
            #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]},"parent_tool_use_id":null,"uuid":"u3"}"#,
            #"{"type":"user","message":{"role":"user","content":"note"},"parent_tool_use_id":null,"uuid":"u4","isReplay":true,"isSynthetic":true,"origin":{"kind":"human"}}"#,
            #"{"type":"user","message":{"role":"user","content":"helper"},"parent_tool_use_id":"t9","uuid":"u5","isReplay":true,"origin":{"kind":"human"}}"#,
        ].joined(separator: "\n") + "\n").utf8))
        #expect(seen == ["Hello"])
    }
}

/// The catch-up message a merge sends, and the short line shown for it.
@Suite struct MergeTests {
    init() { Sandbox.prepare() }

    @Test func catchUpReadsBackAsShortLine() {
        let d = Date(timeIntervalSince1970: 1_796_000_000)
        let text = Merger.catchUp([("Truck trade-in", d, "- **Decided** keep the XLT"),
                                   ("Dealer emails", d, "- **Open** reply to the dealer")])
        #expect(text.hasPrefix(Merger.marker))
        #expect(text.contains("2 older chats"))
        #expect(text.contains("- **Decided** keep the XLT"))
        #expect(Merger.shown(text) == "merged 2 chats into this one: Truck trade-in, Dealer emails")
        #expect(Merger.shown(Merger.catchUp([("Solo", d, "x")])) == "merged 1 chat into this one: Solo")
    }
}

/// Move Here stops a chat's idle terminal session, and leaves a busy one alone.
@Suite(.serialized) @MainActor struct MoveHereTests {
    private func terminalSession(status: String) throws -> (Process, String) {
        Sandbox.prepare()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["30"]
        try p.run()
        let sid = UUID().uuidString.lowercased()
        let dir = Paths.agentHome.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let entry: [String: Any] = ["pid": Int(p.processIdentifier), "sessionId": sid, "status": status]
        try JSONSerialization.data(withJSONObject: entry).write(to: dir.appendingPathComponent("\(p.processIdentifier).json"))
        return (p, sid)
    }

    @Test func movesAnIdleSession() async throws {
        let (p, sid) = try terminalSession(status: "idle")
        defer { if p.isRunning { p.terminate() } }
        let chat = Chat.fixture(IMRef(key: sid), lines: [], screenName: "Mover")
        #expect(AppState.shared.elsewhereSession(sid)?.idle == true)
        #expect(await chat.moveHere() == nil)
        #expect(!p.isRunning)
    }

    @Test func waitsForABusySession() async throws {
        let (p, sid) = try terminalSession(status: "busy")
        defer { p.terminate() }
        let chat = Chat.fixture(IMRef(key: sid), lines: [], screenName: "Mover")
        #expect(await chat.moveHere() != nil)
        #expect(p.isRunning)
    }
}

/// Sign-in status still parses when a shell profile prints around the JSON.
@Suite struct AuthStatusTests {
    init() { Sandbox.prepare() }

    @Test func skipsShellNoise() {
        let out = "Welcome back!\n{\n  \"loggedIn\": true,\n  \"email\": \"me@example.com\"\n}\n"
        #expect(Auth.jsonObject(in: out)?["loggedIn"] as? Bool == true)
        #expect(Auth.jsonObject(in: "command not found") == nil)
    }
}

/// Talks to the real CLI. Opt in with `SIM_LIVE=1 swift test --filter LiveCLITests`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIM_LIVE"] == "1")) @MainActor
struct LiveCLITests {
    init() { Sandbox.prepare() }

    @Test func oneOffCallReturns() async {
        let r = await AgentCLI.run("--version", timeout: 30)
        #expect(r.status == 0)
        #expect(!r.output.isEmpty)
    }

    @Test func downloadsAndVerifiesLatestRelease() async throws {
        let (data, _) = try await URLSession.shared.data(from: Updater.releaseAPI)
        let obj = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let version = String(try #require(obj["tag_name"] as? String).dropFirst())
        let zip = URL(string: "https://github.com/greyski/sim/releases/download/v\(version)/SIM.zip")!
        let app = try await Updater.download(zip, expecting: version, bundleID: "io.github.greyski.sim")
        #expect(FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/MacOS/SIM").path))
        await #expect(throws: Updater.UpdateError.self) {
            _ = try await Updater.download(zip, expecting: "0.0.1", bundleID: "io.github.greyski.sim")
        }
    }

    @Test func chatAnswersAndStops() async throws {
        var reply: String?, sessionId: String?
        let link = AgentLink {
            if case .finished(_, let text) = $0 { reply = text }
            if case .started(let sid, _) = $0 { sessionId = sid }
        }
        try link.start(cwd: FileManager.default.temporaryDirectory, resume: nil)
        link.send("Reply with just the word: pong")
        for _ in 0..<120 where reply == nil { try await Task.sleep(for: .milliseconds(500)) }
        #expect(reply?.lowercased().contains("pong") == true)
        link.stop()
        #expect(!link.isRunning)
        // Don't leave a "pong" chat in the Buddy List.
        if let sessionId {
            let projects = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
            for dir in (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(sessionId + ".jsonl"))
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(sessionId))
            }
        }
    }
}

/// Open chats are saved as they open and close; quitting keeps the list for next launch.
@Suite(.serialized) @MainActor struct OpenChatsTests {
    @Test func savedOnOpenClearedOnCloseKeptOnQuit() {
        Sandbox.prepare()
        let state = AppState.shared
        let a = Sandbox.buddies[0].id, b = Sandbox.buddies[1].id
        defer { state.quitting = false; state.unregister(a); state.unregister(b) }
        state.register(a, window: nil)
        state.register(b, window: nil)
        state.register(a, window: nil)
        #expect(state.openChats.suffix(2) == [a, b])
        #expect(UserDefaults.standard.stringArray(forKey: AppState.openChatsKey)?.suffix(2) == [a, b])
        state.unregister(a)
        #expect(!state.openChats.contains(a))
        state.quitting = true
        state.unregister(b)
        #expect(state.openChats.contains(b))
    }
}

/// Version comparison and the bundle swap behind in-app updates.
@Suite struct UpdaterTests {
    init() { Sandbox.prepare() }

    @Test func comparesVersionsNumerically() {
        #expect(Updater.isNewer("0.3.2", than: "0.3.1"))
        #expect(Updater.isNewer("0.10.0", than: "0.9.9"))
        #expect(Updater.isNewer("1.0", than: "0.99.1"))
        #expect(!Updater.isNewer("0.3.1", than: "0.3.1"))
        #expect(!Updater.isNewer("0.3.0", than: "0.3.1"))
    }

    @Test func swapReplacesTheApp() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("swap-\(UUID().uuidString)")
        let dest = dir.appendingPathComponent("Applications/SIM.app"), app = dir.appendingPathComponent("new/SIM.app")
        defer { try? fm.removeItem(at: dir) }
        for (url, text) in [(dest, "old"), (app, "new")] {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            try text.write(to: url.appendingPathComponent("v"), atomically: true, encoding: .utf8)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", Updater.swapScript(pid: 999_999, app: app, dest: dest, reopen: false)]
        try p.run()
        p.waitUntilExit()
        #expect(try String(contentsOf: dest.appendingPathComponent("v"), encoding: .utf8) == "new")
        #expect(!fm.fileExists(atPath: dest.path + ".old"))
        #expect(!fm.fileExists(atPath: app.path))
    }
}

/// Work steps show while a reply is on its way, then give way to it.
@Suite struct StepLineTests {
    init() { Sandbox.prepare() }

    private func assistant(_ blocks: String) -> String {
        #"{"type":"assistant","message":{"role":"assistant","content":["# + blocks + "]}}"
    }
    private let tool = #"{"type":"tool_use","name":"Bash","input":{"command":"ls","description":"List files"}}"#
    private let text = #"{"type":"text","text":"Done."}"#

    @Test func replyReplacesStepsBeforeIt() throws {
        var lines = [ChatLine(kind: .me, text: "Go")]
        for raw in [assistant(tool), assistant(tool)] {
            let obj = try #require(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
            ChatLine.add(Transcript.assistantLines(obj), to: &lines)
        }
        #expect(lines.map(\.kind) == [.me, .step, .step])
        let reply = try #require(try JSONSerialization.jsonObject(with: Data(assistant(text).utf8)) as? [String: Any])
        ChatLine.add(Transcript.assistantLines(reply), to: &lines)
        #expect(lines.map(\.kind) == [.me, .agent])
    }

    /// Interrupting with a new message (or Stop) clears the steps too.
    @Test func nextMessageClearsSteps() {
        var lines = [ChatLine(kind: .me, text: "Go"), ChatLine(kind: .step, text: "List files")]
        ChatLine.add([ChatLine(kind: .me, text: "Wait")], to: &lines)
        #expect(lines.map(\.kind) == [.me, .me])
        lines.append(ChatLine(kind: .step, text: "List files"))
        ChatLine.add([ChatLine(kind: .system, text: "stopped.")], to: &lines)
        #expect(lines.map(\.kind) == [.me, .me, .system])
    }

    @Test func historyKeepsOnlyUnansweredSteps() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let records = [#"{"type":"user","message":{"role":"user","content":"Go"}}"#,
                       assistant(tool), assistant(text + "," + tool), assistant(tool)]
        try (records.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        #expect(Transcript.load(url).map(\.kind) == [.me, .agent, .step, .step])
    }
}

/// Replies arrive as one message per paragraph, like separate IMs.
@Suite struct ParagraphTests {
    init() { Sandbox.prepare() }

    @Test func blankLinesSplitMessages() {
        #expect(Transcript.paragraphs("One.\n\nTwo.\nStill two.\n\n\nThree.") == ["One.", "Two.\nStill two.", "Three."])
    }

    @Test func fencesListsAndLeadInsStayWhole() {
        let text = "Here's the plan:\n\n- a\n\n- b\n  more b\n\n```\nx\n\ny\n```\n\nDone."
        #expect(Transcript.paragraphs(text) == ["Here's the plan:\n\n- a\n\n- b\n  more b", "```\nx\n\ny\n```", "Done."])
    }

    @Test func choicesBlockBecomesItsOwnCard() throws {
        let raw = #"{"type":"assistant","message":{"content":[{"type":"text","text":"Pick one.\n\n```choices\nWhich?\n- A\n- B\n```"}]}}"#
        let obj = try #require(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        let lines = Transcript.assistantLines(obj)
        #expect(lines.count == 2)
        #expect(lines[0].choices == nil && lines[1].rendered == nil && lines[1].choices?.options == ["A", "B"])
    }
}

@Suite @MainActor struct BuddyIconTests {
    init() { Sandbox.prepare() }

    @Test func catalogShipsWithImages() {
        #expect(IconCatalog.entries.count > 1300)
        #expect(IconCatalog.groups.count == 8)
        #expect(IconCatalog.ids.allSatisfy { IconCatalog.image($0) != nil })
    }

    @Test func searchMatchesNamesAndIds() {
        #expect(IconCatalog.filter(group: "", query: "lollipop").map(\.id) == ["lollipop"])
        #expect(IconCatalog.filter(group: "", query: "pickup").map(\.id).contains("pickup_truck"))
        #expect(IconCatalog.filter(group: "Food & Drink", query: "").contains { $0.id == "pizza" })
    }

    @Test func backgroundDefaultsToTheBuddysIcon() {
        let sid = "style-test-\(UUID().uuidString)"
        #expect(BuddyIcons.wall(for: sid) == IconCatalog.robot)
        BuddyIcons.set("cat", for: sid)
        #expect(BuddyIcons.wall(for: sid) == "cat")
        BuddyIcons.setWall("", for: sid)
        #expect(BuddyIcons.wall(for: sid) == "")
    }

    @Test func buddyColorCanChange() {
        let sid = "style-test-\(UUID().uuidString)"
        _ = Tints.tint(for: sid)
        let other = Tint.all.first { $0.name != Tints.saved(sid)?.name }!
        Tints.keep(other, for: sid)
        #expect(Tints.saved(sid)?.name == other.name)
    }

    @Test func buddiesStartAsTheRobot() {
        #expect(BuddyIcons.icon(for: nil) == IconCatalog.robot)
        #expect(IconCatalog.image(IconCatalog.robot) != nil)
    }
}

/// Side answers are told to the main agent as notes; a reloaded chat shows them as the
/// question and answer, not the note.
@Suite @MainActor struct TriageTests {
    init() { Sandbox.prepare() }

    @Test func noteReadsBackAsQuestionAndAnswer() {
        let note = Triage.note(asked: "Did you resume the iOS work?", answered: "Yes, the list screen builds.")
        let lines = Triage.lines(note + "\n\n" + Triage.note(asked: "And the tests?", answered: "All pass.")
                                 + "\n\nNow add a login screen.")
        #expect(lines.map(\.kind) == [.me, .agent, .me, .agent, .me])
        #expect(lines.map(\.text) == ["Did you resume the iOS work?", "Yes, the list screen builds.",
                                      "And the tests?", "All pass.", "Now add a login screen."])
    }

    @Test func noteAloneHasNoTrailingMessage() {
        let lines = Triage.lines(Triage.note(asked: "Q\nwith two lines", answered: "A"))
        #expect(lines.map(\.text) == ["Q\nwith two lines", "A"])
    }

    @Test func noRouteInTheSandbox() async {
        #expect(await Triage.route("hi", context: "", canInterrupt: true, canSide: true) == nil)
        #expect(await Triage.side("hi", sessionId: "x", cwd: URL(fileURLWithPath: "/tmp")) == nil)
    }
}

/// A wallpaper eases up to speed and back down to a full stop, never jumping.
@Suite struct WallpaperDriftTests {
    init() { Sandbox.prepare() }

    private func run(_ d: inout WallpaperDrift, seconds: Double, moving: Bool, record: (Double) -> Void = { _ in }) {
        for _ in 0..<Int(seconds * 60) {
            d.advance(by: 1.0 / 60, moving: moving)
            record(d.velocity)
        }
    }

    @Test func easesUpToSpeed() {
        var d = WallpaperDrift()
        var speeds: [Double] = []
        run(&d, seconds: WallpaperDrift.ramp + 0.1, moving: true) { speeds.append($0) }
        #expect(speeds.first! < WallpaperDrift.speed * 0.01)
        #expect(zip(speeds, speeds.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(d.velocity == WallpaperDrift.speed)
    }

    @Test func easesToAFullStop() {
        var d = WallpaperDrift(throttle: 1)
        var speeds: [Double] = []
        run(&d, seconds: 0.5, moving: false) { speeds.append($0) }
        // Still gliding halfway through the slowdown.
        #expect(d.velocity > WallpaperDrift.speed * 0.3)
        run(&d, seconds: WallpaperDrift.ramp, moving: false) { speeds.append($0) }
        #expect(zip(speeds, speeds.dropFirst()).allSatisfy { $0 >= $1 })
        #expect(d.velocity == 0)
        let parked = d.offset
        run(&d, seconds: 1, moving: false)
        #expect(d.offset == parked)
    }

    @Test func offsetWrapsWithinOnePeriod() {
        var d = WallpaperDrift(throttle: 1)
        run(&d, seconds: 30, moving: true)
        #expect(d.offset >= 0 && d.offset < WallpaperDrift.period)
    }

    /// A long gap between frames moves it no more than a short frame would.
    @Test func longGapsAreClamped() {
        var d = WallpaperDrift(throttle: 1)
        d.advance(by: 60, moving: true)
        #expect(d.offset <= WallpaperDrift.speed * 0.1 + 1e-9)
    }
}

@Suite @MainActor struct ModelTests {
    init() { Sandbox.prepare() }

    @Test func overrideWinsOverDefault() {
        #expect(Models.resolve(override: "haiku", fallback: "opus") == "haiku")
        #expect(Models.resolve(override: nil, fallback: "opus") == "opus")
        #expect(Models.resolve(override: nil, fallback: "") == nil)
        #expect(Models.resolve(override: nil, fallback: nil) == nil)
    }

    @Test func lastModelReadsTheNewestRecordedModel() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("model-\(UUID().uuidString).jsonl")
        try [#"{"message":{"model":"claude-sonnet-5-5"}}"#, #"{"message":{"model":"<synthetic>"}}"#,
             #"{"message":{"model":"claude-opus-5-5"}}"#, #"{"type":"user"}"#]
            .joined(separator: "\n").write(to: f, atomically: true, encoding: .utf8)
        #expect(Models.lastModel(in: f) == "claude-opus-5-5")
        #expect(Models.lastModel(in: f.appendingPathExtension("missing")) == nil)
    }

    @Test func cliDefaultPrefersSettingsThenRecentChat() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let settings = dir.appendingPathComponent("settings.json")
        let recent = dir.appendingPathComponent("recent.jsonl")
        try #"{"message":{"model":"claude-haiku-5-5"}}"#.write(to: recent, atomically: true, encoding: .utf8)
        #expect(Models.cliDefault(settings: settings, recent: recent) == "claude-haiku-5-5")
        try #"{"model":"sonnet"}"#.write(to: settings, atomically: true, encoding: .utf8)
        #expect(Models.cliDefault(settings: settings, recent: recent) == "sonnet")
        #expect(Models.cliDefault(settings: dir.appendingPathComponent("none.json"), recent: nil) == nil)
    }

    @Test func argsOmitTheFlagForTheDefault() {
        #expect(Models.args("sonnet") == ["--model", "sonnet"])
        #expect(Models.args(Models.resolve(override: nil, fallback: "")) == [])
    }

    @Test(arguments: [("claude-opus-5-5", "Opus 5.5"), ("claude-fable-5-2", "Fable 5.2"),
                      ("claude-haiku-5-5-20261001", "Haiku 5.5"), ("claude-sonnet-5-5[1m]", "Sonnet 5.5"),
                      ("claude-opus-5", "Opus 5"), ("opus", "Opus"), ("1234", "1234")])
    func labelsFromIds(_ id: String, _ label: String) { #expect(Models.label(id: id) == label) }

    @Test func overridePersistsBySessionId() throws {
        let id = Sandbox.buddies[3].id
        Models.keep("haiku", for: id)
        #expect(Models.override(for: id) == "haiku")
        #expect(Models.resolved(Models.override(for: id)) == "haiku")
        #expect(Models.override(for: Sandbox.buddies[4].id) == nil)
        let file = Paths.appSupport.appendingPathComponent("models.json")
        let saved = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
        #expect(saved[id] == "haiku")
        #expect(Chat(ref: IMRef(key: id)).modelOverride == "haiku")
        Models.keep(nil, for: id)
        #expect(Models.override(for: id) == nil)
    }

    @Test func newChatUsesTheDefaultUntilPicked() {
        let chat = Chat(ref: IMRef(key: "new:98:model-test"))
        #expect(chat.modelOverride == nil)
        #expect(chat.model == Models.fallback)
        chat.setModel("sonnet")
        #expect(chat.model == "sonnet")
        #expect(chat.modelLabel == "Sonnet")
        #expect(chat.lines.last?.text == "Now using Sonnet.")
    }
}

/// Reply messages that arrive together show one at a time.
@Suite @MainActor struct PacingTests {
    init() { Sandbox.prepare() }

    private func chat(pace: Double) -> Chat {
        let c = Chat.fixture(IMRef(key: "new:98:pacing-\(UUID().uuidString)"), lines: [], screenName: "Pacer")
        c.pace = pace
        return c
    }

    private func agent(_ t: String) -> ChatLine { ChatLine(kind: .agent, text: t) }

    @Test func pauseGrowsWithLengthWithinLimits() {
        #expect(Chat.pause(characters: 0) == 0.6)
        #expect(abs(Chat.pause(characters: 100) - 1.65) < 0.0001)
        #expect(Chat.pause(characters: 5000) == 2.2)
        #expect(Chat.pause(before: ChatLine(kind: .step, text: "Reading a file")) == 0)
    }

    @Test func firstShowsNowAndTheRestFollowInOrder() async {
        let c = chat(pace: 0.01)
        c.receive([agent("one"), agent("two"), agent("three")])
        #expect(c.lines.map(\.text) == ["one"])
        #expect(c.typing)
        for _ in 0..<200 where !c.pending.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(c.lines.map(\.text) == ["one", "two", "three"])
        #expect(!c.typing)
    }

    @Test func newLinesQueueBehindPendingOnes() {
        let c = chat(pace: 100)
        c.receive([agent("one"), agent("two")])
        c.receive([agent("three")])
        #expect(c.lines.map(\.text) == ["one"])
        #expect(c.pending.map(\.text) == ["two", "three"])
        c.flush()
    }

    @Test func stopShowsEverythingAtOnce() {
        let c = chat(pace: 100)
        c.receive([agent("one"), agent("two"), agent("three")])
        c.stop()
        #expect(c.lines.map(\.text) == ["one", "two", "three"])
        #expect(!c.typing)
        // The next reply starts fresh, so its first message shows right away.
        c.receive([agent("four"), agent("five")])
        #expect(c.lines.map(\.text) == ["one", "two", "three", "four"])
        c.flush()
    }

    @Test func stepsDontWait() {
        let c = chat(pace: 100)
        c.receive([agent("one")])
        c.receive([ChatLine(kind: .step, text: "Reading a file")])
        #expect(c.lines.map(\.text) == ["one", "Reading a file"])
        // Behind waiting text a step keeps its place, then clears when the text shows.
        c.receive([agent("two"), ChatLine(kind: .step, text: "Searching")])
        #expect(c.lines.map(\.text) == ["one", "Reading a file"])
        c.flush()
        #expect(c.lines.map(\.text) == ["one", "two", "Searching"])
    }

    @Test func unpacedShowsEverythingAtOnce() {
        let c = chat(pace: 0)
        c.receive([agent("one"), agent("two")])
        #expect(c.lines.map(\.text) == ["one", "two"])
        #expect(!c.typing)
    }
}
