import SwiftUI

/// The little point on a speech bubble, pointing up; rotate it to point elsewhere.
public struct BubbleTail: Shape {
    /// Open leaves out the base, for outlining just the two sides.
    var closed: Bool

    public init(closed: Bool = true) { self.closed = closed }

    public func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        if closed { p.closeSubpath() }
        return p
    }
}
