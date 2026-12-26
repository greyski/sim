import Testing
@testable import SIM

@Suite struct TerminalOutputTests {
    @Test func plainLinesDropEscapesAndPickTheRealError() {
        let raw = "^DStarting authentication for \"x\"…\r\n\u{1B}]8;;https://a.b/c\u{07}link\u{1B}]8;;\u{07}\r\n\u{1B}[1G\u{1B}[0JCouldn't complete authentication for \"x\": denied.\r\n\r\n"
        let lines = AgentCLI.plainLines(raw)
        #expect(lines == ["Starting authentication for \"x\"…", "link", "Couldn't complete authentication for \"x\": denied."])
    }
}
