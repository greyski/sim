import SwiftUI

/// A bold status line ending in cycling dots; unfilled dots are drawn clear so the width holds.
/// Runs `scroll` as it comes and goes, so the transcript keeps its end in view.
public struct ActivityText: View {
    let base: String
    let scroll: () -> Void
    @Environment(\.activityDots) private var pinnedDots
    public init(_ base: String, scroll: @escaping () -> Void = {}) {
        self.base = base
        self.scroll = scroll
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 0.45)) { ctx in
            let n = pinnedDots.map { min(max($0, 1), 3) } ?? Int(ctx.date.timeIntervalSinceReferenceDate / 0.45) % 3 + 1
            Text(base) + Text(String(repeating: ".", count: n))
                + Text(String(repeating: ".", count: 3 - n)).foregroundStyle(.clear)
        }
        .font(.callout.weight(.bold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .onAppear(perform: scroll)
        .onDisappear(perform: scroll)
    }
}
