import Foundation
import os
import SIMCore

/// One saved conversation, shown as a buddy in the Buddy List.
struct Buddy: Identifiable, Hashable {
    /// The session id.
    let id: String
    let path: URL
    /// The app's own title if any, else `baseTitle`.
    var title: String
    /// The agent's own title, or the first prompt.
    let baseTitle: String
    let cwd: String?
    let modified: Date
    /// Tooltip text, formatted once.
    let info: String
    /// The agent the chat runs on; it never changes.
    let backend: BackendID

    init(id: String, path: URL, title: String, cwd: String?, modified: Date, backend: BackendID) {
        self.id = id
        self.backend = backend
        self.path = path
        self.title = title
        self.baseTitle = title
        self.cwd = cwd
        self.modified = modified
        var t = "Last active \(modified.formatted(date: .abbreviated, time: .shortened))"
        if let cwd { t += "\nIn \(cwd.replacingOccurrences(of: NSHomeDirectory(), with: "~"))" }
        info = t
    }
}
