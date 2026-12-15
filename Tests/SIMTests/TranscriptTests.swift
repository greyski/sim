import Foundation
import Testing
@testable import SIM

extension Sandboxed {
    @Suite struct SessionTitleTests {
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

    /// Work steps show while a reply is on its way, then give way to it.
    @Suite struct StepLineTests {
        private func assistant(_ blocks: String) -> String {
            #"{"type":"assistant","message":{"role":"assistant","content":["# + blocks + "]}}"
        }
        private let tool = #"{"type":"tool_use","name":"Bash","input":{"command":"ls","description":"List files"}}"#
        private let text = #"{"type":"text","text":"Done."}"#

        @Test func replyReplacesStepsBeforeIt() throws {
            var lines = [ChatLine(kind: .me, text: "Go")]
            for raw in [assistant(tool), assistant(tool)] {
                let obj = try #require(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
                ChatLine.add(Lines.lines(Transcript.assistantItems(obj)), to: &lines)
            }
            #expect(lines.map(\.kind) == [.me, .step, .step])
            let reply = try #require(try JSONSerialization.jsonObject(with: Data(assistant(text).utf8)) as? [String: Any])
            ChatLine.add(Lines.lines(Transcript.assistantItems(reply)), to: &lines)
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

        @Test func historyHidesSummariesOfEarlierMessages() throws {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jsonl")
            defer { try? FileManager.default.removeItem(at: url) }
            let records = [#"{"type":"user","message":{"role":"user","content":"Go"}}"#,
                           #"{"type":"user","isCompactSummary":true,"message":{"role":"user","content":"Summary of earlier work"}}"#,
                           #"{"type":"user","message":{"role":"user","content":"Next"}}"#]
            try (records.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
            #expect(Transcript.load(url).map(\.text) == ["Go", "Next"])
        }
    }

    /// Casual replies arrive as one message per paragraph, like separate IMs;
    /// formatted replies stay one message.
    @Suite struct ParagraphTests {
        @Test func formattedRepliesStayWhole() {
            let report = "## Summary\n\nFixed it.\n\n### Next\n\nShip it."
            #expect(Lines.paragraphs(report) == [report])
            for text in ["Intro.\n\n> quoted", "Intro.\n\n| a | b |\n|---|---|\n| 1 | 2 |",
                         "Intro.\n\n---\n\nAfter.", "Intro.\n\n```swift\nx\n```", "Steps.\n\n1. one\n2. two"] {
                #expect(Lines.paragraphs(text) == [text])
            }
        }

        @Test func questionBlocksAloneDontKeepARepliesWhole() {
            #expect(Lines.paragraphs("Hi.\n\nPick one.\n\n```choices\nWhich?\n- A\n- B\n```").count == 3)
            #expect(!Lines.isFormatted("A #hashtag and 3.5 apples.\n\n#nospace"))
        }

        @Test func blankLinesSplitMessages() {
            #expect(Lines.paragraphs("One.\n\nTwo.\nStill two.\n\n\nThree.") == ["One.", "Two.\nStill two.", "Three."])
        }

        @Test func leadInsStayWithWhatFollows() {
            #expect(Lines.paragraphs("Here's why:\n\nIt broke.\n\nDone.") == ["Here's why:\n\nIt broke.", "Done."])
        }

        @Test func choicesBlockBecomesItsOwnCard() throws {
            let raw = #"{"type":"assistant","message":{"content":[{"type":"text","text":"Pick one.\n\n```choices\nWhich?\n- A\n- B\n```"}]}}"#
            let obj = try #require(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
            let lines = Lines.lines(Transcript.assistantItems(obj))
            #expect(lines.count == 2)
            #expect(lines[0].choices == nil && lines[1].rendered == nil && lines[1].choices?.options == ["A", "B"])
        }

        /// Any agent's items become the same lines: replies split IM style, tool steps as
        /// status lines, and SIM's own messages as their short line.
        @Test func agentItemsBecomeLines() {
            let lines = Lines.lines([.user("Fix the test"), .step("Read Upload.swift"), .reply("Found it.\n\nFixed."),
                                     .user(Handoff.message(TopicSplit.marker, shown: "Moved here", body: "Brief"))])
            #expect(lines.map(\.kind) == [.me, .step, .agent, .agent, .note])
            #expect(lines.map(\.text) == ["Fix the test", "Read Upload.swift", "Found it.", "Fixed.", "Moved here"])
        }

        @Test func claudeToolCallsBecomeSteps() throws {
            let raw = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read","input":{"file_path":"/a/Upload.swift"}},{"type":"text","text":"Done."}]}}"#
            let obj = try #require(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
            #expect(Transcript.items(obj) == [.step("Read Upload.swift"), .reply("Done.")])
        }
    }

    /// Side answers are told to the main agent as notes; a reloaded chat shows them as the
    /// question and answer, not the note.
    @Suite @MainActor struct TriageTests {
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

        /// A side helper works beside the main agent in the same folder, so it must
        /// never be able to write, run commands, start agents or reach tool servers.
        @Test func sideHelperCanOnlyLook() throws {
            let allowed: Set = ["Read", "Grep", "Glob", "WebSearch", "WebFetch"]
            #expect(Set(ClaudeBackend.sideTools).isSubset(of: allowed))
            let args = ClaudeBackend.sideArguments(sessionId: "abc")
            let tools = try #require(args.firstIndex(of: "--tools").map { args[$0 + 1] })
            #expect(Set(tools.split(separator: ",").map(String.init)) == Set(ClaudeBackend.sideTools))
            #expect(args.contains("--strict-mcp-config"))
            #expect(args.contains("--no-chrome"))
            #expect(args.contains("--no-session-persistence"))
            #expect(!args.contains("--allowed-tools") && !args.contains("--mcp-config"))
        }

        @Test func noRouteInTheSandbox() async {
            #expect(await Triage.route("hi", context: "", canInterrupt: true, canSide: true, on: Backends.get(.claude)) == nil)
            #expect(await Triage.side("hi", sessionId: "x", cwd: URL(fileURLWithPath: "/tmp"), on: Backends.get(.claude)) == nil)
        }
    }

    /// The catch-up message a merge sends, and the short line shown for it.
    @Suite struct MergeTests {
        @Test func catchUpReadsBackAsShortLine() {
            let d = Date(timeIntervalSince1970: 1_796_000_000)
            let text = Merger.catchUp([("Truck trade-in", d, "- **Decided** keep the XLT"),
                                       ("Dealer emails", d, "- **Open** reply to the dealer")])
            #expect(text.hasPrefix(Merger.marker))
            #expect(text.contains("- **Decided** keep the XLT"))
            #expect(Merger.shown(text) == Merger.shown(count: 2, titles: ["Truck trade-in", "Dealer emails"]))
            #expect(Merger.shown(Merger.catchUp([("Solo", d, "x")])) == Merger.shown(count: 1, titles: ["Solo"]))
        }
    }
}
