import AppKit
import SwiftUI

/// Opens and tracks IM windows.
///
/// IM windows are plain `NSWindow`s hosting an `IMView`, not a SwiftUI
/// `WindowGroup`: a `WindowGroup` restores its windows on relaunch and macOS 14
/// offers no way to opt out. These windows are non-restorable, so a relaunch
/// opens the Buddy List alone.
///
/// Showing a chat that is already open focuses its existing window. New
/// windows are positioned by `AppState.place(_:)` before they first appear.
/// The set of open windows keeps them alive until they close; on close the
/// hosting controller is released first so the view's `onDisappear` runs.
@MainActor
enum IMWindows {
    private static var open: Set<NSWindow> = []

    static func show(_ ref: IMRef) {
        if let sid = ref.sessionId, AppState.shared.focus(sid) { return }
        let w = window(IMView(ref: ref))
        open.insert(w)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            MainActor.assumeIsolated {
                w.contentViewController = nil
                open.remove(w)
            }
        }
        AppState.shared.place(w)
        w.makeKeyAndOrderFront(nil)
    }

    /// A chat window hosting `view`, not yet shown.
    static func window(_ view: IMView) -> NSWindow {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.minSize]
        host.sceneBridgingOptions = [.title]
        let w = NSWindow(contentViewController: host)
        // A window made this way ties its title to the controller's, which is
        // nil ("Untitled"); SIM sets the title itself (IMTitle, Chat.attach).
        w.unbind(.title)
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        w.setContentSize(NSSize(width: 560, height: 560))
        w.isRestorable = false
        w.isReleasedWhenClosed = false
        w.tabbingMode = .disallowed
        return w
    }
}
