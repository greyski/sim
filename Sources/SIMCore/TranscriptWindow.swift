import Foundation

/// Which slice of a long transcript is on screen, the selected Find match, and how many
/// lines arrived while the reader was scrolled up. Shows the newest `shown` lines; while
/// scrolled up, the first line shown is pinned so new lines never shift the page.
public struct TranscriptWindow: Equatable, Sendable {
    /// Lines shown at first.
    public static let page = 80

    public private(set) var shown = TranscriptWindow.page
    public private(set) var pinnedStart: Int?
    /// Lines that arrived while scrolled up, for the "new messages" pill.
    public private(set) var unread = 0
    /// Which match is selected, counting from the oldest.
    public private(set) var current = 0
    /// Lines added per "Show earlier messages".
    let more: Int

    public init(more: Int = TranscriptWindow.page) { self.more = more }

    /// Index of the first line shown out of `count`.
    public func start(count: Int) -> Int {
        pinnedStart.map { min($0, count) } ?? max(0, count - shown)
    }

    public mutating func showEarlier() {
        shown += more
        pinnedStart = pinnedStart.map { max(0, $0 - more) }
    }

    /// Counts new lines as unread unless the reader is at the newest ones.
    public mutating func grew(from old: Int, to new: Int, following: Bool) {
        if !following, new > old { unread += new - old }
    }

    /// Back at the newest lines, everything shown stays and the unread count clears;
    /// scrolling up pins the page where it is.
    public mutating func follow(_ following: Bool, count: Int, start: Int) {
        if following {
            if let p = pinnedStart { shown = max(shown, count - p) }
            pinnedStart = nil
            unread = 0
        } else {
            pinnedStart = start
        }
    }

    /// Makes line `index` part of the page if it's among the earlier messages.
    public mutating func reveal(_ index: Int, count: Int, start: Int) {
        guard index < start else { return }
        if pinnedStart != nil { pinnedStart = index } else { shown = count - index }
    }

    public func selected<ID>(in matches: [ID]) -> ID? {
        matches.indices.contains(current) ? matches[current] : nil
    }

    /// Moves the selection `by` matches, wrapping around; false when there are none.
    public mutating func step(_ by: Int, matches: Int) -> Bool {
        guard matches > 0 else { return false }
        current = ((current + by) % matches + matches) % matches
        return true
    }

    public mutating func selectNewest(matches: Int) {
        current = max(0, matches - 1)
    }
}
