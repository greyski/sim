import AppKit
import SnapshotTesting
import SwiftUI
import Testing
@testable import SIM

extension Sandboxed.Windows {
    /// Reference images of the main windows in each look. After an intended change,
    /// rerun with `SNAPSHOT_RECORD=1` and commit the new images.
    @Suite @MainActor struct SnapshotTests {
        enum Look: String, CaseIterable { case light, dark, classic }

        init() { _ = NSApplication.shared }

        // MARK: Buddy List

        @Test(arguments: Look.allCases)
        func buddyList(_ look: Look) async throws {
            try await waitForBuddies()
            try snap(BuddyListView(), size: CGSize(width: 260, height: 420), look: look, name: "buddyList")
        }

        /// Merge Chats with three chats ticked; the largest transcript is kept.
        @Test(arguments: Look.allCases)
        func merge(_ look: Look) async throws {
            try await waitForBuddies()
            let ids = Sandbox.buddies.prefix(3).map(\.id)
            try snap(MergeView(preselected: ids), size: CGSize(width: 440, height: 520), look: look, name: "merge")
        }

        /// The prompt window asking to rename a buddy, and to delete one.
        @Test(arguments: Look.allCases)
        func prompts(_ look: Look) async throws {
            try await waitForBuddies()
            let id = try #require(Sandbox.buddies.first?.id)
            let b = try #require(AppState.shared.buddy(id))
            try snap(PromptView(prompt: .renameBuddy(b)), size: CGSize(width: 340, height: 170), look: look, name: "promptRename")
            try snap(PromptView(prompt: .delete(b, permanently: false)), size: CGSize(width: 340, height: 170), look: look, name: "promptDelete")
        }

        /// The Buddy List note shown when chats can't reach the phone.
        @Test(arguments: Look.allCases)
        func phoneNote(_ look: Look) throws {
            let view = PhoneNote(problem: "Remote Control asks for a one-time confirmation before it's first enabled, and this session can't show it.", canSetUp: true)
                .padding(.vertical, 8)
                .frame(width: 270)
                .background(Theme.body)
            try snap(view, size: CGSize(width: 270, height: 150), look: look, name: "phoneNote")
        }

        @Test(arguments: Look.allCases)
        func settings(_ look: Look) throws {
            try snap(SettingsView().background(Theme.body), size: CGSize(width: 420, height: 362), look: look, name: "settings")
        }

        @Test(arguments: Look.allCases)
        func updateNote(_ look: Look) throws {
            let view = UpdateNote(version: "0.4.0").padding(.vertical, 8).frame(width: 270).background(Theme.body)
            try snap(view, size: CGSize(width: 270, height: 120), look: look, name: "updateNote")
        }

        @Test(arguments: Look.allCases)
        func elsewhereNote(_ look: Look) throws {
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[3].id), lines: [], screenName: Sandbox.buddies[3].name)
            let view = ElsewhereNote(chat: chat).padding(.vertical, 8).frame(width: 460).background(Theme.body)
            try snap(view, size: CGSize(width: 460, height: 90), look: look, name: "elsewhereNote")
        }

        // MARK: IM window

        @Test(arguments: Look.allCases)
        func imWindow(_ look: Look) throws {
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[0].id), lines: [
                ChatLine(kind: .me, text: "Can you help me tidy up the Buddy List code?"),
                ChatLine(kind: .system, text: "Read BuddyListView.swift"),
                ChatLine(kind: .agent, text: "Sure. I'll **split the rows** into their own view and add a `FadingScrollView`. Docs: https://example.com/docs"),
                ChatLine(kind: .agent, text: "Here's the plan:\n\n| # | File | Change |\n|---|---|---|\n| 1 | `BuddyRow.swift` | **New** row view |\n| 2 | Components.swift | Fades |\n\nAll set."),
                ChatLine(kind: .me, text: "Sounds good"),
                ChatLine(kind: .agent, text: "Done.\n\n```choices\nWhat next?\n- Add tests (Recommended)\n- Ship it\n```"),
            ], screenName: Sandbox.buddies[0].name, busy: true, verb: "Befuddling", helpers: ["Check A", "Check B"],
               model: "claude-opus-5-5")
            try snap(IMView(chat: chat), size: CGSize(width: 520, height: 560), look: look, name: "imWindow")
        }

        /// A report using every Markdown block: headings, lists, a quote, code, a rule and a table.
        @Test(arguments: Look.allCases)
        func markdownBlocks(_ look: Look) throws {
            let report = """
            ## Summary
            Fixed the **sign-on** crash and tidied the list.

            ### Changes
            - Moved rows into `BuddyRow`
              - Kept the fade
            1. Build
            2. Test

            > Tests pass on both machines.

            ```swift
            let rows = buddies.map(BuddyRow.init)
            ```

            ---

            | File | Change |
            |---|---|
            | BuddyRow.swift | New |
            """
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[0].id), lines: [
                ChatLine(kind: .me, text: "# Plan\nWhat changed?"),
                ChatLine(kind: .agent, text: report),
                ChatLine(kind: .agent, text: "- one\n- two"),
            ], screenName: Sandbox.buddies[0].name, model: "claude-opus-5-5")
            try snap(IMView(chat: chat), size: CGSize(width: 520, height: 640), look: look, name: "markdownBlocks")
        }

        /// A formatted report reply stays one message; a casual reply splits into IMs.
        @Test(arguments: Look.allCases)
        func reportReply(_ look: Look) throws {
            func reply(_ text: String) -> [ChatLine] {
                let obj: [String: Any] = ["message": ["content": [["type": "text", "text": text]]]]
                return Lines.lines(Transcript.assistantItems(obj))
            }
            let report = """
            The update worked on the test copy.

            ## What changed
            - **Update bar:** asks for the newest version first,
              then installs that one.
            - **Menu:** Check for Updates checks right away.

            ## Not done
            1. The iPhone app doesn't send events yet.
            2. The click itself is still untested.

            > Background checks stay hourly.
            """
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[0].id), lines:
                [ChatLine(kind: .me, text: "Did it work?")] + reply(report)
                + [ChatLine(kind: .me, text: "Nice")] + reply("Thanks!\n\nAnything else?"),
                screenName: Sandbox.buddies[0].name, model: "claude-opus-5-5")
            try snap(IMView(chat: chat), size: CGSize(width: 520, height: 700), look: look, name: "reportReply")
        }

        /// Mid-reply: work steps show in a bubble under the buddy icon, not in the transcript.
        @Test(arguments: Look.allCases)
        func doingBubble(_ look: Look) throws {
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[2].id), lines: [
                ChatLine(kind: .me, text: "Can you check the login page?"),
                ChatLine(kind: .step, text: "Used browser batch"),
                ChatLine(kind: .step, text: "Used javascript tool"),
            ], screenName: Sandbox.buddies[2].name, busy: true, verb: "Pondering", model: "claude-sonnet-5-5")
            try snap(IMView(chat: chat), size: CGSize(width: 460, height: 360), look: look, name: "doingBubble")
        }

        /// An answered single-choice card above an open multiple-choice card.
        @Test(arguments: Look.allCases)
        func choiceCards(_ look: Look) throws {
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[1].id), lines: [
                ChatLine(kind: .agent, text: "```choices\nWhich icon snack?\n- A slice of pizza (Recommended)\n- A cup of coffee\n```"),
                ChatLine(kind: .me, text: "A slice of pizza"),
                ChatLine(kind: .agent, text: "```choices multiple\nWhich toppings?\n- Cheese (Recommended)\n- Olives\n- Basil\n```"),
            ], screenName: Sandbox.buddies[1].name, model: "claude-fable-5-2")
            try snap(IMView(chat: chat), size: CGSize(width: 520, height: 460), look: look, name: "choiceCards")
        }

        /// Find in Chat: the bar with its count, matches marked, the selected one boxed;
        /// an answered multiple-choice card drops its Send button.
        @Test(arguments: Look.allCases)
        func findInChat(_ look: Look) throws {
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[1].id), lines: [
                ChatLine(kind: .me, text: "Which toppings go on the pizza?"),
                ChatLine(kind: .agent, text: "```choices multiple\nWhich toppings?\n- Cheese (Recommended)\n- Olives\n```"),
                ChatLine(kind: .me, text: "Cheese and olives"),
                ChatLine(kind: .agent, text: "Cheese and olives it is. The **pizza** goes in at 450°F."),
            ], screenName: Sandbox.buddies[1].name, model: "claude-fable-5-2")
            chat.find()
            chat.findText = "pizza"
            try snap(IMView(chat: chat), size: CGSize(width: 520, height: 420), look: look, name: "findInChat")
        }

        /// The pill a reader scrolled up in a chat sees when new lines arrive.
        @Test(arguments: Look.allCases)
        func newMessagesPill(_ look: Look) throws {
            try snap(NewMessagesPill(count: 3, tint: Tint.sky.color) {}.padding(20),
                     size: CGSize(width: 260, height: 80), look: look, name: "newMessagesPill")
        }

        /// An open offer to move a separate goal into a new chat.
        @Test(arguments: Look.allCases)
        func splitCard(_ look: Look) throws {
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[3].id), lines: [
                ChatLine(kind: .me, text: "Also, can you help me plan a weekend in Lisbon?"),
                ChatLine(kind: .agent, text: "That's a different goal from the garden.\n\n```split\ntopic: Lisbon weekend\nbrief: Plan a two-day trip to Lisbon.\n```"),
            ], screenName: Sandbox.buddies[3].name, model: "claude-sonnet-5-5")
            try snap(IMView(chat: chat), size: CGSize(width: 520, height: 360), look: look, name: "splitCard")
        }

        /// Ticked rows, checkboxes and Send take the chat's tint, and a hovered row darkens.
        @Test(arguments: Look.allCases)
        func choiceStates(_ look: Look) throws {
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[1].id), lines: [], screenName: Sandbox.buddies[1].name)
            let accent = look == .classic ? Classic.selection : chat.tint.color
            // Built before `snap` turns Classic Mode on, so the theme is picked by hand.
            let ink = look == .classic ? Color.black : Design.ink
            let fill = look == .classic ? Classic.beige : Design.band
            let card = Choices(question: "Which toppings?", options: ["Cheese (Recommended)", "Olives", "Basil"], multiple: true)
            let view = VStack(alignment: .leading, spacing: 12) {
                ChoiceCard(choices: card, answered: false, accent: accent, ink: ink, fill: fill,
                           picks: ["Cheese (Recommended)", "Basil"]) { _ in }
                ChoiceOption(title: "Plain", checked: nil, enabled: true, accent: accent, ink: ink) {}
                ChoiceOption(title: "Hovered", checked: nil, enabled: true, accent: accent, ink: ink,
                             hovering: true) {}
            }
            .padding(16)
            .frame(width: 460, alignment: .topLeading)
            .background(look == .classic ? Classic.beige : chat.tint.body)
            try snap(view, size: CGSize(width: 460, height: 380), look: look, name: "choiceStates")
        }

        /// A long chat scrolled to the end: the default looks fade the top edge.
        @Test(arguments: Look.allCases)
        func imWindowScrolled(_ look: Look) throws {
            let lines = (1...12).flatMap { i in [
                ChatLine(kind: .me, text: "Question number \(i)?"),
                ChatLine(kind: .agent, text: "Answer number \(i), with enough words to wrap onto a second line in a narrow window."),
            ] }
            let chat = Chat.fixture(IMRef(key: Sandbox.buddies[2].id), lines: lines, screenName: Sandbox.buddies[2].name,
                                    model: "claude-haiku-5-5")
            try snap(IMView(chat: chat), size: CGSize(width: 420, height: 420), look: look, name: "imWindowScrolled")
        }

        // MARK: Connections window

        @Test(arguments: Look.allCases)
        func connections(_ look: Look) throws {
            ConnectionStore.shared.stage([
                MCPServer(name: "browser", status: "connected", origin: .session),
                MCPServer(name: "docs", status: "connected", origin: .account),
                MCPServer(name: "issues", status: "failed", error: "Server not reachable", origin: .everywhere),
                MCPServer(name: "notes", status: "needs-auth", origin: .everywhere),
                MCPServer(name: "weather", status: "disabled", origin: .everywhere),
            ], disabled: ["weather"])
            try snap(ConnectionsView(), size: CGSize(width: 420, height: 440), look: look, name: "connections")
        }

        // MARK: Agents window

        @Test(arguments: Look.allCases)
        func signOn(_ look: Look) throws {
            try snap(AgentsView(), size: CGSize(width: 380, height: 300), look: look, name: "agents")
        }

        // MARK: Helpers

        /// Renders `view` off-screen in the given look and compares it with its reference.
        private func snap<V: View>(_ view: V, size: CGSize, look: Look, name: String,
                                   fileID: StaticString = #fileID, file: StaticString = #filePath,
                                   line: UInt = #line, column: UInt = #column) throws {
            Classic.shared.on = look == .classic
            NSApp.appearance = NSAppearance(named: look == .dark ? .darkAqua : .aqua)
            defer { Classic.shared.on = false; NSApp.appearance = nil }
            let host = NSHostingView(rootView: view.environment(\.wallpaperMotion, false).environment(\.activityDots, 3))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: look == .dark ? .darkAqua : .aqua)
            window.contentView = host
            host.frame = CGRect(origin: .zero, size: size)
            settle()
            let record: SnapshotTestingConfiguration.Record = ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1" ? .all : .missing
            withSnapshotTesting(record: record) {
                assertSnapshot(of: host, as: .image(precision: 0.995, perceptualPrecision: 0.98), named: look.rawValue,
                               fileID: fileID, file: file, testName: name, line: line, column: column)
            }
            window.close()
        }

        /// Lets layout, `.task`s and scroll-to-end requests finish.
        private func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        }

        private func waitForBuddies() async throws {
            for _ in 0..<50 where AppState.shared.members.values.joined().count < Sandbox.buddies.count {
                try await Task.sleep(for: .milliseconds(100))
            }
            #expect(AppState.shared.members.values.joined().count == Sandbox.buddies.count)
        }
    }
}
