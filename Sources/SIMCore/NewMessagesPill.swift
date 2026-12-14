import SwiftUI

/// A floating "↓ 3 new messages" button for a reader scrolled up in a chat.
/// Tapping it jumps to the newest line; it never moves the page by itself.
public struct NewMessagesPill: View {
    let count: Int
    let tint: Color
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    public init(count: Int, tint: Color, action: @escaping () -> Void) {
        self.count = count
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        // Tints are pastel in dark mode, so the label goes dark there to stay readable.
        Button(action: action) {
            Label(count == 1 ? "1 new message" : "\(count) new messages", systemImage: "arrow.down")
                .font(.callout.weight(.semibold))
                .foregroundStyle(scheme == .dark ? Color.black.opacity(0.85) : .white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(tint, in: Capsule())
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityHint("Scrolls to the newest message")
    }
}
