import Foundation
import Testing
import SIMCore
@testable import SIM

extension Sandboxed {
    @Suite @MainActor struct ModelTests {
        @Test(arguments: [
            ("haiku", "opus", "haiku"),
            (nil, "opus", "opus"),
            (nil, "", nil),
            (nil, nil, nil),
        ] as [(String?, String?, String?)])
        func overrideWinsOverDefault(_ override: String?, _ fallback: String?, _ resolved: String?) {
            #expect(Models.resolve(override: override, fallback: fallback) == resolved)
        }

        @Test func lastModelReadsTheNewestRecordedModel() throws {
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("model-\(UUID().uuidString).jsonl")
            try [#"{"message":{"model":"claude-sonnet-5-5"}}"#, #"{"message":{"model":"<synthetic>"}}"#,
                 #"{"message":{"model":"claude-opus-5-5"}}"#, #"{"type":"user"}"#]
                .joined(separator: "\n").write(to: f, atomically: true, encoding: .utf8)
            #expect(ClaudeModels.lastModel(in: f) == "claude-opus-5-5")
            #expect(ClaudeModels.lastModel(in: f.appendingPathExtension("missing")) == nil)
        }

        @Test func cliDefaultPrefersSettingsThenRecentChat() throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cli-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let settings = dir.appendingPathComponent("settings.json")
            let recent = dir.appendingPathComponent("recent.jsonl")
            try #"{"message":{"model":"claude-haiku-5-5"}}"#.write(to: recent, atomically: true, encoding: .utf8)
            #expect(ClaudeModels.cliDefault(settings: settings, recent: recent) == "claude-haiku-5-5")
            try #"{"model":"sonnet"}"#.write(to: settings, atomically: true, encoding: .utf8)
            #expect(ClaudeModels.cliDefault(settings: settings, recent: recent) == "sonnet")
            #expect(ClaudeModels.cliDefault(settings: dir.appendingPathComponent("none.json"), recent: nil) == nil)
        }

        @Test func argsOmitTheFlagForTheDefault() {
            #expect(ClaudeModels.args("sonnet") == ["--model", "sonnet"])
            #expect(ClaudeModels.args(nil) == [])
        }

        @Test(arguments: [("claude-opus-5-5", "Opus 5.5"), ("claude-fable-5-2", "Fable 5.2"),
                          ("claude-haiku-5-5-20261001", "Haiku 5.5"), ("claude-sonnet-5-5[1m]", "Sonnet 5.5"),
                          ("claude-opus-5", "Opus 5"), ("opus", "Opus"), ("1234", "1234")])
        func labelsFromIds(_ id: String, _ label: String) { #expect(ClaudeModels.label(id: id) == label) }

        @Test func overridePersistsBySessionId() throws {
            let id = Sandbox.buddies[3].id
            Models.keep("haiku", for: id)
            #expect(Models.override(for: id) == "haiku")
            #expect(Models.resolved(Models.override(for: id), on: .claude) == "haiku")
            #expect(Models.override(for: Sandbox.buddies[4].id) == nil)
            let file = Paths.appSupport.appendingPathComponent("models.json")
            let saved = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
            #expect(saved[id] == "haiku")
            #expect(Chat(ref: IMRef(key: id)).modelOverride == "haiku")
            Models.keep(nil, for: id)
            #expect(Models.override(for: id) == nil)
        }

        /// Picking a model changes the chat's model without adding a line to it.
        @Test func newChatUsesTheDefaultUntilPicked() {
            let chat = Chat(ref: IMRef(key: "new:98:model-test"))
            #expect(chat.modelOverride == nil)
            #expect(chat.model == Models.fallback(for: chat.agent.id))
            chat.setModel("sonnet")
            #expect(chat.model == "sonnet")
            #expect(chat.modelLabel == "Sonnet")
            #expect(chat.lines.isEmpty)
        }
    }

    /// Reply messages that arrive together show one at a time.
    @Suite @MainActor struct PacingTests {
        private func chat(pace: Double) -> Chat {
            let c = Chat.fixture(IMRef(key: "new:98:pacing-\(UUID().uuidString)"), lines: [], screenName: "Pacer")
            c.pace = pace
            return c
        }

        private func agent(_ t: String) -> ChatLine { ChatLine(kind: .agent, text: t) }

        @Test func pauseGrowsWithLengthWithinLimits() {
            let pauses = [0, 20, 100, 300, 5_000, 50_000].map { Chat.pause(characters: $0) }
            // Always a beat, never a long wait.
            #expect(pauses.allSatisfy { $0 > 0 && $0 <= 3 })
            #expect(zip(pauses, pauses.dropFirst()).allSatisfy { $0 <= $1 })
            #expect(pauses[2] > pauses[0])
            // Very long messages hit the cap.
            #expect(pauses[4] == pauses[5])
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

    /// Move Here stops a chat's idle terminal session, and leaves a busy one alone.
    @Suite(.serialized) @MainActor struct MoveHereTests {
        private func terminalSession(status: String) throws -> (Process, String) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sleep")
            p.arguments = ["30"]
            try p.run()
            let sid = UUID().uuidString.lowercased()
            let dir = ClaudeBackend.home.appendingPathComponent("sessions")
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
}

extension Sandboxed.Windows {
    /// Open chats are saved as they open and close; quitting keeps the list for next launch.
    @Suite(.serialized) @MainActor struct OpenChatsTests {
        @Test func savedOnOpenClearedOnCloseKeptOnQuit() {
            let state = AppState.shared
            let a = Sandbox.buddies[0].id, b = Sandbox.buddies[1].id
            defer { state.quitting = false; state.unregister(a); state.unregister(b) }
            state.register(a, window: nil)
            state.register(b, window: nil)
            state.register(a, window: nil)
            #expect(state.openChats.suffix(2) == [a, b])
            #expect(Paths.defaults.stringArray(forKey: AppState.openChatsKey)?.suffix(2) == [a, b])
            state.unregister(a)
            #expect(!state.openChats.contains(a))
            state.quitting = true
            state.unregister(b)
            #expect(state.openChats.contains(b))
        }
    }
}

extension Sandboxed {
    @Suite @MainActor struct PresenceTests {
        /// A buddy keeps showing work while its helpers or background tasks run after the turn.
        @Test func backgroundWorkKeepsTheBuddyWorking() {
            let s = AppState.shared, id = "presence-\(UUID().uuidString)"
            let p = s.presence(id)
            s.setBusy(id, true)
            s.setWorkingInBackground(id, true)
            s.setBusy(id, false)
            #expect(p.busy && s.isWorking(id))
            s.setWorkingInBackground(id, false)
            #expect(!p.busy && !s.isWorking(id))
        }

        /// An alert names the question a turn ended on, until the person answers it.
        @Test func alertsAskWhenTheTurnEndsOnAQuestion() {
            let ask = ChatLine(kind: .agent, text: "Ready.\n\n```choices\nShip it now?\n- Yes (Recommended)\n- Later\n```")
            func chat(_ lines: [ChatLine]) -> Chat {
                Chat.fixture(IMRef(key: "new:96:ask-\(UUID().uuidString)"), lines: lines, screenName: "Asker")
            }
            #expect(chat([ChatLine(kind: .me, text: "Go"), ask]).openQuestion == "Ship it now?")
            #expect(chat([ask, ChatLine(kind: .me, text: "Yes")]).openQuestion == nil)
            #expect(chat([ask, ChatLine(kind: .agent, text: "All done.")]).openQuestion == nil)
            let split = ChatLine(kind: .agent, text: "```split\ntopic: Garden beds\nbrief: Plan them.\n```")
            #expect(chat([split]).openQuestion == "Start a new chat for \"Garden beds\"?")
            #expect(PushNote(chat: "c", name: "SIMba", question: "Ship it now?").body == "Asks: Ship it now?")
            #expect(PushNote(chat: "c", name: "SIMba").body == "SIMba is done.")
        }

        /// A buddy alerts once when all its work ends, not when the turn hands off to
        /// background work, nor when it wakes back up before settling, nor while in front.
        @Test func doneAlertsFireOnceWhenWorkEnds() async throws {
            let s = AppState.shared, a = DoneAlerts.shared, id = "done-\(UUID().uuidString)"
            var posted: [String] = []
            var front = false
            let (post, inFront, settle) = (a.post, a.inFront, a.settle)
            defer { (a.post, a.inFront, a.settle) = (post, inFront, settle) }
            a.post = { note in if note.chat == id { posted.append(note.chat) } }
            a.inFront = { _ in front }
            a.settle = .milliseconds(50)

            s.setBusy(id, true)
            s.setWorkingInBackground(id, true)
            s.setBusy(id, false)
            s.setWorkingInBackground(id, false)
            s.setBusy(id, true)            // woke back up before settling
            try await Task.sleep(for: .milliseconds(150))
            #expect(posted.isEmpty)

            s.setBusy(id, false)
            for _ in 0..<100 where posted.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
            #expect(posted == [id])

            front = true
            s.setBusy(id, true)
            s.setBusy(id, false)
            try await Task.sleep(for: .milliseconds(150))
            #expect(posted == [id])
        }
    }
}
