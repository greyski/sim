import AppKit
import SwiftUI

/// Opens and tracks IM windows.
///
/// Plain `NSWindow`s rather than a `WindowGroup`, which restores its windows on relaunch
/// with no opt-out on macOS 14. On close the hosting controller is released first so the
/// view's `onDisappear` runs.
@MainActor
enum IMWindows {
    private static var open: Set<NSWindow> = []
    private static var closeObservers: [ObjectIdentifier: NSObjectProtocol] = [:]

    static func show(_ ref: IMRef) {
        if let sid = ref.sessionId, AppState.shared.focus(sid) { return }
        present(IMView(ref: ref))
    }

    /// Opens a window for a chat made elsewhere.
    static func show(_ chat: Chat) { present(IMView(chat: chat)) }

    private static func present(_ view: IMView) {
        let w = window(view)
        open.insert(w)
        let id = ObjectIdentifier(w)
        closeObservers[id] = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            MainActor.assumeIsolated {
                // Removing the observer releases this closure, and with it the window.
                if let token = closeObservers.removeValue(forKey: id) { NotificationCenter.default.removeObserver(token) }
                w.contentViewController = nil
                open.remove(w)
            }
        }
        AppState.shared.place(w)
        // A quiet start reopens windows behind whatever is in use.
        if AppState.shared.settling { w.orderBack(nil) } else { w.makeKeyAndOrderFront(nil) }
    }

    /// A chat window hosting `view`, not yet shown.
    static func window(_ view: IMView) -> NSWindow {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.minSize]
        host.sceneBridgingOptions = [.title]
        let w = NSWindow(contentViewController: host)
        // Windows made this way take the controller's nil title ("Untitled"); we set it
        // ourselves (IMTitle, Chat.attach).
        w.unbind(.title)
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        w.setContentSize(NSSize(width: 560, height: 560))
        w.isRestorable = false
        w.isReleasedWhenClosed = false
        w.tabbingMode = .disallowed
        return w
    }
}
