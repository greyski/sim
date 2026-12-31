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
            var empty = InputHistory()
            #expect(empty.older(draft: "") == nil)
        }

        @Test func typingIsNeverReplaced() {
            var h = InputHistory(["first"])
            #expect(h.older(draft: "half typed") == nil)
            #expect(h.older(draft: "") == "first")
            #expect(h.older(draft: "first, edited") == nil)
            #expect(h.newer(draft: "first, edited") == nil)
            #expect(h.older(draft: "") == "first")
        }
    }
}
