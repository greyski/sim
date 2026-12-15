import Foundation
import Testing
@testable import SIM

extension Sandboxed {
    /// Replays stream-json events through `ClaudeLink`, and sends it control requests.
    @Suite @MainActor struct ClaudeLinkTests {
        private func helpers(_ lines: [String]) -> [[String]] {
            var seen: [[String]] = []
            let link = ClaudeLink { if case .backgroundTasks(let agents, _) = $0 { seen.append(agents) } }
            link.consume(Data((lines.joined(separator: "\n") + "\n").utf8))
            return seen
        }

        @Test func countsHelpersAndDropsFinishedOnes() {
            let seen = helpers([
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
            let seen = helpers([
                #"{"type":"system","subtype":"task_started","task_id":"a","task_type":"local_agent","description":"Wait 30s"}"#,
                #"{"type":"system","subtype":"task_started","task_id":"s","parent_task_id":"a","task_type":"local_bash","description":"sleep 30"}"#,
                #"{"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"s","task_type":"local_bash"}]}"#,
            ])
            #expect(seen == [["Wait 30s"]])
        }

        /// A command the main reply backgrounds shows up until it finishes (event order as the CLI sends it).
        @Test func showsBackgroundCommands() {
            let seen = helpers([
                #"{"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"x","task_type":"local_bash","description":"Run scan"}]}"#,
                #"{"type":"system","subtype":"task_started","task_id":"x","task_type":"local_bash","description":"Run scan","is_backgrounded":true}"#,
                #"{"type":"system","subtype":"task_notification","task_id":"x","status":"completed"}"#,
                #"{"type":"system","subtype":"background_tasks_changed","tasks":[]}"#,
            ])
            #expect(seen == [["Run scan"], []])
        }

        /// Replayed user messages: our own are dropped, one typed on the phone becomes `remoteMessage`.
        @Test func dropsOwnEchoesAndPassesPhoneMessages() {
            var seen: [String] = []
            let link = ClaudeLink { if case .remoteMessage(let t) = $0 { seen.append(t) } }
            let mine = link.send(AgentInput("Hello from SIM"))
            link.consume(Data(([
                #"{"type":"user","message":{"role":"user","content":"Hello from SIM"},"parent_tool_use_id":null,"uuid":"\#(mine)","isReplay":true}"#,
                #"{"type":"user","message":{"role":"user","content":[{"text":"Hello","type":"text"}]},"parent_tool_use_id":null,"uuid":"fceccfb2-9cfe-8b34-921d-8f9fe35fbaa9","isReplay":true,"origin":{"kind":"human"}}"#,
                #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]},"parent_tool_use_id":null,"uuid":"u3"}"#,
                #"{"type":"user","message":{"role":"user","content":"note"},"parent_tool_use_id":null,"uuid":"u4","isReplay":true,"isSynthetic":true,"origin":{"kind":"human"}}"#,
                #"{"type":"user","message":{"role":"user","content":"helper"},"parent_tool_use_id":"t9","uuid":"u5","isReplay":true,"origin":{"kind":"human"}}"#,
            ].joined(separator: "\n") + "\n").utf8))
            #expect(seen == ["Hello"])
        }

        /// Pictures go inline after the text; other files and oversized pictures don't.
        @Test func picturesGoInlineAfterTheText() throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let photo = dir.appendingPathComponent("a.JPG"), notes = dir.appendingPathComponent("b.txt")
            let huge = dir.appendingPathComponent("c.png")
            try Data([1, 2]).write(to: photo)
            try Data("x".utf8).write(to: notes)
            try Data(count: AgentInput.maxImage + 1).write(to: huge)
            let input = AgentInput("look", files: [photo, notes, huge])
            #expect(input.images.map(\.mime) == ["image/jpeg"])
            let blocks = try #require(ClaudeLink.content(input) as? [[String: Any]])
            #expect(blocks.map { $0["type"] as? String } == ["text", "image"])
            #expect((blocks[1]["source"] as? [String: Any])?["data"] as? String == Data([1, 2]).base64EncodedString())
            #expect(ClaudeLink.content(AgentInput("plain")) as? String == "plain")
        }

        @Test func controlFailsWhenNotRunning() async {
            let link = ClaudeLink { _ in }
            guard case .failure = await link.connections() else {
                Issue.record("expected a failure"); return
            }
        }
    }

    /// The CLI's connection status reply.
    @Suite struct ConnectionTests {
        @Test func decodesStatusReply() throws {
            let json = Data(#"{"mcpServers":[{"name":"browser","status":"failed","error":"Extension not reachable","scope":"dynamic"},{"name":"docs","status":"connected","config":{"type":"x"}}]}"#.utf8)
            let list = try #require(MCPServer.list(from: json))
            #expect(list.map(\.name) == ["browser", "docs"])
            #expect(list[0].canReconnect && !list[0].isConnected)
            #expect(list[1].isConnected && !list[1].canReconnect)
            #expect(list[0].label != list[1].label)
        }
    }

    /// Talks to the real CLI. Opt in with `SIM_LIVE=1 swift test --filter LiveCLITests`.
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["SIM_LIVE"] == "1")) @MainActor
    struct LiveCLITests {
        @Test func oneOffCallReturns() async {
            let r = await AgentCLI.run(ClaudeBackend.command, "--version", timeout: 30)
            #expect(r.status == 0)
            #expect(!r.output.isEmpty)
        }

        @Test func downloadsAndVerifiesLatestRelease() async throws {
            let (tag, page) = try #require(await Updater.latestRelease())
            #expect(page.absoluteString.hasSuffix("/releases/tag/\(tag)"))
            let version = String(tag.dropFirst())
            let zip = Updater.downloadURL(tag: tag)
            let app = try await Updater.download(zip, expecting: version, bundleID: "io.github.greyski.sim")
            #expect(FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/MacOS/SIM").path))
            await #expect(throws: Updater.UpdateError.self) {
                _ = try await Updater.download(zip, expecting: "0.0.1", bundleID: "io.github.greyski.sim")
            }
        }

        @Test func chatAnswersAndStops() async throws {
            var reply: String?, sessionId: String?
            let link = ClaudeLink {
                if case .finished(_, let text, _) = $0 { reply = text }
                if case .started(let sid, _) = $0 { sessionId = sid }
            }
            try link.start(SessionStart(cwd: FileManager.default.temporaryDirectory))
            link.send(AgentInput("Reply with just the word: pong"))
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
}
