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

extension ActivityText {
    /// "<name> is <verb>...", or "typing" when the agent names no verb.
    public static func typing(_ name: String, verb: String, scroll: @escaping () -> Void = {}) -> ActivityText {
        ActivityText("\(name) is \(verb.isEmpty ? "typing" : verb.lowercased())", scroll: scroll)
    }

    /// "<name> has 2 background tasks running...", while helpers or background commands work.
    public static func backgroundTasks(_ name: String, count: Int, scroll: @escaping () -> Void = {}) -> ActivityText {
        ActivityText("\(name) has \(count) background task\(count == 1 ? "" : "s") running", scroll: scroll)
    }

    /// While a copy of the chat answers a message sent mid-reply.
    public static func answeringOnSide(_ name: String, scroll: @escaping () -> Void = {}) -> ActivityText {
        ActivityText("\(name) is answering you on the side", scroll: scroll)
    }

    /// What answering on the side means, for a tooltip or an expanded row.
    public static let sideAnswerDetail = "Your message didn't stop the work. A copy of this chat is answering it."
}
