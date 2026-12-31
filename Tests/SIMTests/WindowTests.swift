import AppKit
import Testing
@testable import SIM

extension Sandboxed.Windows {
    /// A message's text view drops its selection when focus moves elsewhere.
    @Suite @MainActor struct MessageSelectionTests {
        @Test func selectionClearsWhenFocusMoves() {
            _ = NSApplication.shared
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let a = MessageText.FittingTextView(usingTextLayoutManager: false)
            let b = MessageText.FittingTextView(usingTextLayoutManager: false)
            for (i, tv) in [a, b].enumerated() {
                tv.frame = CGRect(x: 0, y: CGFloat(i) * 100, width: 300, height: 100)
                tv.isEditable = false
                tv.isSelectable = true
                tv.string = "Some message text"
                window.contentView?.addSubview(tv)
            }
            #expect(window.makeFirstResponder(a))
            a.setSelectedRange(NSRange(location: 0, length: 4))
            #expect(a.selectedRange().length == 4)
            #expect(window.makeFirstResponder(b))
            #expect(a.selectedRange().length == 0)
        }
    }

    /// A chat window keeps its "you : buddy - Instant Message" title once shown.
    @Suite @MainActor struct IMWindowTitleTests {
        @Test func titleSurvivesShowing() async throws {
            _ = NSApplication.shared
            // A new chat has no session, so the Buddy List snapshots aren't affected.
            let chat = Chat.fixture(IMRef(key: "new:99:title-test"), lines: [ChatLine(kind: .me, text: "Hi")],
                                    screenName: "TitleTester")
            let w = IMWindows.window(IMView(chat: chat))
            defer { w.close() }
            w.orderFront(nil)
            for _ in 0..<50 where w.title != IMTitle.text(chat) { try await Task.sleep(for: .milliseconds(20)) }
            #expect(w.title == IMTitle.text(chat))
        }
    }
}
