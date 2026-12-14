import SwiftUI

/// One thin bar for the usage limit: how much of the 5-hour allowance is used,
/// orange from 75% and red from 90%, and full and red while any limit is reached.
/// Refreshes each minute so a passed reset reads as fresh.
public struct UsageBars: View {
    let limits: UsageLimits
    let tint: Color

    public init(limits: UsageLimits, tint: Color) {
        self.limits = limits
        self.tint = tint
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let fraction = limits.fraction(at: context.date)
            Self.bar(fraction, color: color(fraction))
                .help("Usage Limit")
                .accessibilityElement()
                .accessibilityLabel("Usage Limit")
                .accessibilityValue("\(Int((fraction * 100).rounded()))% used")
        }
    }

    /// Drawn rather than a system progress bar, which turns gray in inactive windows.
    static func bar(_ fraction: Double, color: Color) -> some View {
        Capsule()
            .fill(color.opacity(0.2))
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(color).frame(width: max(g.size.height, g.size.width * fraction))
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
