import CoreGraphics
import Testing
import SIMCore

extension Sandboxed {
    /// A transcript follows new rows only while the reader is at the bottom, and
    /// never pulls them back once they've started scrolling up.
    @Suite struct ScrollFollowTests {
        @Test func followsAtTheBottomAndWithinTheSlack() {
            let f = ScrollFollow()
            #expect(f.follows(distance: 0))
            #expect(f.follows(distance: ScrollFollow.slack))
            #expect(!f.follows(distance: ScrollFollow.slack + 1))
        }

        @Test func aSmallScrollUpStopsFollowingEvenInsideTheSlack() {
            var f = ScrollFollow()
            f.readerScrolledUp(canMove: true)
            f.moved(to: 20)
            #expect(!f.follows(distance: 20))
            // New rows arriving don't bring it back; only the reader returning does.
            #expect(!f.follows(distance: 55))
        }

        @Test func comingBackToTheBottomFollowsAgain() {
            var f = ScrollFollow()
            f.readerScrolledUp(canMove: true)
            f.moved(to: 300)
            #expect(!f.follows(distance: 300))
            f.moved(to: ScrollFollow.reattach)
            #expect(f.follows(distance: ScrollFollow.reattach))
        }

        @Test func scrollingUpWithNothingAboveChangesNothing() {
            var f = ScrollFollow()
            f.readerScrolledUp(canMove: false)
            #expect(f.follows(distance: 0))
        }
    }
}
