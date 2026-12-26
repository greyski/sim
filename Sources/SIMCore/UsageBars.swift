import SwiftUI

/// One thin bar for the usage limit: how much of the 5-hour allowance is used,
/// orange from 75% and red from 90%, and full and red while any limit is reached.
/// Refreshes each minute so a passed reset reads as fresh. While `active` (an
/// agent is working, so usage is being spent), a shine sweeps across the bar.
public struct UsageBars: View {
    let limits: UsageLimits
    let tint: Color
    var active: Bool
    /// Whose limits these are, when more than one agent shows a bar.
    var name: String?

    public init(limits: UsageLimits, tint: Color, active: Bool = false, name: String? = nil) {
        self.limits = limits
        self.tint = tint
        self.active = active
        self.name = name
    }

    private var title: String { name.map { "\($0) Usage Limit" } ?? "Usage Limit" }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let fraction = limits.fraction(at: context.date)
            let used = "\(Int((fraction * 100).rounded()))% used"
            Self.bar(fraction, color: color(fraction), shining: active)
                .help("\(title): \(used)")
                .accessibilityElement()
                .accessibilityLabel(title)
                .accessibilityValue(used)
        }
    }

    /// Drawn rather than a system progress bar, which turns gray in inactive windows.
    static func bar(_ fraction: Double, color: Color, shining: Bool = false) -> some View {
        Capsule()
            .fill(color.opacity(0.2))
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(color)
                        .overlay { if shining { Shine().clipShape(Capsule()) } }
                        .frame(width: max(g.size.height, g.size.width * fraction))
                }
            }
            .frame(height: 5)
    }

    func color(_ fraction: Double) -> Color {
        if fraction >= 0.9 { return .red }
        if fraction >= 0.75 { return .orange }
        return tint
    }
}

/// A hard-edged white segment racing left to right, over and over: its head pulls
/// ahead and its tail catches up, like a Material indeterminate progress bar.
/// Still with Reduce Motion.
private struct Shine: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let period = 1.5

    /// Smoothstep: eases in and out over 0...1.
    static func ease(_ x: Double) -> Double {
        let c = min(max(x, 0), 1)
        return c * c * (3 - 2 * c)
    }

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { context in
                GeometryReader { g in
                    let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
                    let head = Self.ease(t / 0.65) * g.size.width
                    let tail = Self.ease((t - 0.35) / 0.65) * g.size.width
                    Rectangle().fill(.white.opacity(0.6))
                        .frame(width: max(head - tail, 0))
                        .offset(x: tail)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
