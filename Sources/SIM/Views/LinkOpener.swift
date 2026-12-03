import AppKit
import SwiftUI

/// Routes links clicked in a transcript.
///
/// File URLs are revealed in Finder. Web URLs open in Google Chrome when it is
/// installed; otherwise the system's default handler takes them.
enum LinkOpener {
    @MainActor static func open(_ url: URL) -> OpenURLAction.Result {
        if url.isFileURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return .handled
        }
        if let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration())
            return .handled
        }
        return .systemAction
    }
}
