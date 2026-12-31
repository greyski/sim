import Foundation
import os
import Testing
@testable import SIM

@Suite struct TerminalOutputTests {
    @Test func signInPageIsFoundOnceAcrossChunks() {
        let found = OSAllocatedUnfairLock<[URL]>(initialState: [])
        let finder = PageFinder { url in found.withLock { $0.append(url) } }
        let page = "https://auth.example/authorize?a=1&redirect_uri=http%3A%2F%2Flocalhost%3A5%2Fcallback"
        let raw = "Starting authentication…\r\nIf the browser didn't open, visit:\r\n  \u{1B}]8;;\(page)\u{07}\(page)\u{1B}]8;;\u{07}\r\n\r\nWaiting… \(page)\r\n"
        let data = Data(raw.utf8)
        let cut = raw.utf8.count / 2
        finder.read(data.prefix(cut))
        #expect(found.withLock { $0 }.isEmpty)
        finder.read(data.dropFirst(cut))
        #expect(found.withLock { $0 } == [URL(string: page)!])
    }

    @Test func plainLinesDropEscapesAndPickTheRealError() {
        let raw = "^DStarting authentication for \"x\"…\r\n\u{1B}]8;;https://a.b/c\u{07}link\u{1B}]8;;\u{07}\r\n\u{1B}[1G\u{1B}[0JCouldn't complete authentication for \"x\": denied.\r\n\r\n"
        let lines = AgentCLI.plainLines(raw)
        #expect(lines == ["Starting authentication for \"x\"…", "link", "Couldn't complete authentication for \"x\": denied."])
    }
}
