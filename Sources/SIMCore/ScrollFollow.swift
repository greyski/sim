import CoreGraphics

/// Decides whether a transcript should keep its newest rows in view.
/// It follows while the reader is at the bottom, and lets go the moment they
/// scroll up, however little, until they come back down.
public struct ScrollFollow: Equatable, Sendable {
    /// How far above the bottom still counts as "at the bottom"; rows can finish
    /// sizing after a scroll, which leaves a small gap.
    public static let slack: CGFloat = 60
    /// How close to the bottom the reader must return before following resumes.
    public static let reattach: CGFloat = 8

    /// True once the reader has scrolled up and not yet come back.
    public private(set) var detached = false

    public init() {}

    /// `distance` is how far the content's end sits below the visible area.
    public func follows(distance: CGFloat) -> Bool {
        !detached && distance <= Self.slack
    }

    /// The reader scrolled toward earlier rows. `canMove` is false when there's
    /// nothing above to scroll to, where the gesture changes nothing.
    public mutating func readerScrolledUp(canMove: Bool) {
        if canMove { detached = true }
    }

    /// The view came to rest at `distance` by scrolling, not by content growing.
    public mutating func moved(to distance: CGFloat) {
        if distance <= Self.reattach { detached = false }
    }
}
