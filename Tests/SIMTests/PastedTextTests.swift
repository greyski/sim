import Testing
import SIMCore
@testable import SIM

extension Sandboxed {
    /// Long pastes stand in the message box as short placeholders and go out in full.
    @Suite struct PastedTextTests {
        @Test func onlyLongPastesAreShortened() {
            #expect(!PastedText.isLong("one line"))
            #expect(!PastedText.isLong("two\nlines\n"))
            #expect(PastedText.isLong("a\nb\nc"))
            #expect(PastedText.isLong(String(repeating: "x", count: PastedText.minCharacters)))
        }

        @Test func countsLinesIgnoringTrailingBreaks() {
            #expect(PastedText.lineCount("a\nb\nc\n\n") == 3)
            #expect(PastedText.lineCount("a\r\nb") == 2)
            #expect(PastedText.lineCount("") == 0)
        }

        @Test func placeholdersNumberEachPasteAndSayHowBig() {
            var p = PastedText()
            #expect(p.placeholder(for: "a\nb\nc") == "[Pasted text #1 +3 lines]")
            #expect(p.placeholder(for: String(repeating: "x", count: 900)) == "[Pasted text #2 900 characters]")
        }

        @Test func sendingPutsTheTextBack() {
            var p = PastedText()
            let first = p.placeholder(for: "line 1\nline 2\nline 3")
            let second = p.placeholder(for: "x\ny\nz")
            #expect(p.expand("Look at \(first) and \(second)") == "Look at line 1\nline 2\nline 3 and x\ny\nz")
        }

        @Test func anEditedPlaceholderStaysAsTyped() {
            var p = PastedText()
            _ = p.placeholder(for: "a\nb\nc")
            #expect(p.expand("[Pasted text #1 +3 lin") == "[Pasted text #1 +3 lin")
        }

        @Test func htmlMessagesGetEscapedText() {
            var p = PastedText()
            let token = p.placeholder(for: "<b>\nx & y\nz")
            #expect(p.expand("<P>\(token)</P>", escape: MessageHTML.escapeText) == "<P>&lt;b&gt;<BR>x &amp; y<BR>z</P>")
        }
    }
}
