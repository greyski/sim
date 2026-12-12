import AppKit
import SwiftUI

/// Routes transcript links: files are revealed in Finder, web links open in Chrome if installed.
enum LinkOpener {
    @MainActor static func open(_ url: URL) -> OpenURLAction.Result {
        handle(url) ? .handled : .systemAction
    }

    /// Opens a link clicked outside SwiftUI, falling back to the system's handler.
    @MainActor static func openNow(_ url: URL) {
        if !handle(url) { NSWorkspace.shared.open(url) }
    }

    /// Reveals files and sends web links to Chrome; false if neither applies.
    @MainActor private static func handle(_ url: URL) -> Bool {
        if url.isFileURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return true
        }
        if let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration())
            return true
        }
        return false
    }
}
