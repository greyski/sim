import Foundation

/// Messages SIM writes to an agent for the person, such as a merge's catch-up
/// or a split's brief. Each starts with a marker, so the transcript shows a
/// short line in its place.
enum Handoff {
    /// Markers of messages whose first line, after the marker, is that short line.
    nonisolated static let markers = [TopicSplit.marker, InvitedBuddies.marker]

    /// `body` goes to the agent after `shown`, the line the transcript keeps.
    nonisolated static func message(_ marker: String, shown: String, body: String) -> String {
        "\(marker) \(shown)\n\n\(body)"
    }

    /// The short line for a message SIM wrote, or nil for the person's own words.
    nonisolated static func shown(_ text: String) -> String? {
        if text.hasPrefix(Merger.marker) { return Merger.shown(text) }
        guard let marker = markers.first(where: text.hasPrefix) else { return nil }
        let first = text.dropFirst(marker.count).prefix { $0 != "\n" }
        return first.trimmingCharacters(in: .whitespaces)
    }

    /// Opens a new chat whose first message is `text`. `topic` names the chat;
    /// `group` is the Buddy List group it joins.
    @MainActor
    static func newChat(_ text: String, topic: String, group: String?, agent: BackendID) -> Chat {
        let chat = Chat(ref: .fresh(agent: agent))
        chat.group = group
        chat.send(text, display: shown(text), topic: topic)
        IMWindows.show(chat)
        return chat
    }

    /// False on timeout.
    @MainActor
    static func wait(seconds: Double, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end { return false }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return true
    }
}
