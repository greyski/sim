import SwiftUI

/// A note between a chat's transcript and its composer, saying why the chat can't go on
/// right now: a symbol, a bold title, a short explanation, and the buttons that fix it.
public struct ChatNote<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    let ink: Color
    let fill: Color
    let actions: Actions

    public init(symbol: String, title: String, message: String, ink: Color = Design.ink, fill: Color = Design.band,
                @ViewBuilder actions: () -> Actions) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.ink = ink
        self.fill = fill
        self.actions = actions()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            actions
        }
        .foregroundStyle(ink)
        .noteBackground(fill)
    }
}

extension View {
    /// The padded, softly shaded panel behind a note.
    public func noteBackground(_ fill: Color) -> some View {
        padding(10).background(RoundedRectangle(cornerRadius: 8).fill(fill.opacity(0.7)))
    }
}
