import AppKit
import Testing
@testable import SIM

@Suite @MainActor struct MessageHTMLTests {
    init() { Sandbox.prepare() }

    @Test func plainTextIsNotEncoded() {
        let s = NSAttributedString(string: "hi", attributes: [.font: FormatController.baseFont])
        #expect(MessageHTML.encode(s) == nil)
    }

    /// System colors resolve per appearance (labelColor is white in dark mode), so they're never sent.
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
    @Test func splitsTrailingBlock() throws {
        let text = "Pick one.\n\n```choices\nWhich color?\n- Red (Recommended)\n- Blue\n```"
        let (body, c) = Choices.split(text)
        let choices = try #require(c)
        #expect(body == "Pick one.")
        #expect(choices.question == "Which color?")
        #expect(choices.options == ["Red (Recommended)", "Blue"])
        #expect(Choices.answer(choices.options[0]) == "Red")
    }

    @Test func noBlockMeansNoChoices() {
        #expect(Choices.split("Plain reply").choices == nil)
        #expect(Choices.split("```choices\nNo options here\n```").choices == nil)
    }
}

/// Replays stream-json events through `AgentLink` to check helper tracking.
@Suite @MainActor struct HelperTrackingTests {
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
}
