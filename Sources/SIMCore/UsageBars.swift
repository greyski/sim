import SwiftUI

/// One thin bar per usage window, orange from 75% and red from 90%, with the
/// exact figure on hover; a window that's hit its limit shows when it resets instead.
/// Refreshes each minute so a passed reset reads as fresh.
public struct UsageBars: View {
    let limits: UsageLimits
    let tint: Color
    /// All windows on one line, for a narrow strip; otherwise one row each.
    let compact: Bool

    public init(limits: UsageLimits, tint: Color, compact: Bool = false) {
        self.limits = limits
        self.tint = tint
        self.compact = compact
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let windows = limits.current(at: context.date)
            if compact {
                HStack(spacing: 14) {
                    ForEach(windows) { row($0, now: context.date) }
                }
            } else {
                VStack(spacing: 5) {
                    ForEach(windows) { row($0, now: context.date) }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func row(_ w: UsageLimits.Window, now: Date) -> some View {
        let color = Self.color(w, tint: tint)
        return HStack(spacing: compact ? 5 : 8) {
            Text(w.label)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: compact ? nil : 70, alignment: .leading)
            if w.blocked {
                // Nothing more runs until then, so the reset time replaces the bar.
                Text("Until \(UsageLimits.resetText(w.resets, now: now))")
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                Self.bar(min(max(w.used, 0), 1), color: color)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(w.percent)% used")
        .help("\(w.label) limit: \(w.percent)% used, resets \(UsageLimits.resetText(w.resets, now: now))")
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

    public static func color(_ w: UsageLimits.Window, tint: Color) -> Color {
        if w.blocked || w.percent >= 90 { return .red }
        if w.percent >= 75 { return .orange }
        return tint
    }
}
