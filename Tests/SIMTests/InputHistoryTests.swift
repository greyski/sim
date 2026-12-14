import Testing
import SIMCore

extension Sandboxed {
    @Suite struct InputHistoryTests {
        @Test func upAndDownStepThroughEarlierMessages() {
            var h = InputHistory(["first", "second"])
            #expect(h.older(draft: "") == "second")
            #expect(h.older(draft: "second") == "first")
            #expect(h.older(draft: "first") == "first")
            #expect(h.newer(draft: "first") == "second")
            #expect(h.newer(draft: "second") == "")
            #expect(h.newer(draft: "") == nil)
        }

        @Test func typingIsNeverReplaced() {
            var h = InputHistory(["first"])
            #expect(h.older(draft: "half typed") == nil)
            #expect(h.older(draft: "") == "first")
            #expect(h.older(draft: "first, edited") == nil)
            #expect(h.newer(draft: "first, edited") == nil)
            #expect(h.older(draft: "") == "first")
        }

        @Test func nothingToRecallInANewChat() {
            var h = InputHistory()
            #expect(h.older(draft: "") == nil)
        }

        @Test func searchIgnoresCaseAndAccents() {
            let text = "Café menu: CAFE prices"
            #expect(TextSearch.ranges(of: "cafe", in: text).map { String(text[$0]) } == ["Café", "CAFE"])
            #expect(TextSearch.contains("MENU", in: text))
            #expect(!TextSearch.contains("", in: text))
        }
    }
}
