import Testing
import SIMCore

extension Sandboxed {
    /// A long transcript shows its newest page, grows by "Show earlier", holds still
    /// while the reader is scrolled up, and steps through Find's matches.
    @Suite struct TranscriptWindowTests {
        @Test func showsTheNewestPageAndGrowsOnRequest() {
            var w = TranscriptWindow(more: 50)
            #expect(w.start(count: 30) == 0)
            #expect(w.start(count: 200) == 200 - TranscriptWindow.page)
            w.showEarlier()
            #expect(w.start(count: 200) == 200 - TranscriptWindow.page - 50)
        }

        /// Scrolled up, the page holds still and new lines count as unread; at the bottom
        /// the page moves with them. Coming back down clears the count and keeps the page.
        @Test(arguments: [false, true])
        func newLines(following: Bool) {
            var w = TranscriptWindow()
            let start = w.start(count: 100)
            w.follow(following, count: 100, start: start)
            w.grew(from: 100, to: 103, following: following)
            let page = following ? start + 3 : start
            #expect(w.start(count: 103) == page)
            #expect(w.unread == (following ? 0 : 3))
            w.follow(true, count: 103, start: page)
            #expect(w.unread == 0)
            #expect(w.start(count: 103) == page)
        }

        @Test func revealBringsAnEarlierLineIntoThePage() {
            var w = TranscriptWindow()
            let start = w.start(count: 300)
            w.reveal(10, count: 300, start: start)
            #expect(w.start(count: 300) == 10)
            w.follow(false, count: 300, start: 10)
            w.reveal(4, count: 300, start: 10)
            #expect(w.start(count: 300) == 4)
        }

        @Test func findStepsWrapAround() {
            var w = TranscriptWindow()
            let none = w.step(1, matches: 0)
            #expect(!none)
            w.selectNewest(matches: 3)
            #expect(w.selected(in: ["a", "b", "c"]) == "c")
            _ = w.step(1, matches: 3)
            #expect(w.current == 0)
            _ = w.step(-1, matches: 3)
            #expect(w.current == 2)
        }
    }
}
