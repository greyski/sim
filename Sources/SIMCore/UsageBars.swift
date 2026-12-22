import SwiftUI

/// One thin bar for the usage limit: how much of the 5-hour allowance is used,
/// orange from 75% and red from 90%, and full and red while any limit is reached.
/// Refreshes each minute so a passed reset reads as fresh. While `active` (an
/// agent is working, so usage is being spent), a shine sweeps across the bar.
public struct UsageBars: View {
    let limits: UsageLimits
    let tint: Color
    var active: Bool

    public init(limits: UsageLimits, tint: Color, active: Bool = false) {
        self.limits = limits
        self.tint = tint
        self.active = active
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let fraction = limits.fraction(at: context.date)
            Self.bar(fraction, color: color(fraction), shining: active)
                .help("Usage Limit")
                .accessibilityElement()
                .accessibilityLabel("Usage Limit")
                .accessibilityValue("\(Int((fraction * 100).rounded()))% used")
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

/// A soft white band sweeping left to right, over and over. Still with Reduce Motion.
private struct Shine: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let period = 1.6

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { context in
                GeometryReader { g in
                    let band = max(g.size.width * 0.35, 24)
                    let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
                    LinearGradient(colors: [.white.opacity(0), .white.opacity(0.8), .white.opacity(0)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: band)
                        .offset(x: -band + (g.size.width + band) * t)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
