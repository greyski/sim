import SIMCore
import SwiftUI

/// Shows `PhoneLink.notice` over the app: a spinner while the Mac is still working,
/// gone a few seconds after it's done. Tap to dismiss.
struct NoticeBanner: View {
    private var link = PhoneLink.shared

    var body: some View {
        ZStack {
            if let n = link.notice {
                HStack(spacing: 10) {
                    if !n.done { ProgressView() }
                    Text(n.text)
                        .font(.footnote.weight(.medium))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background {
                    Capsule().fill(.regularMaterial).shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                }
                .padding(.horizontal, 16)
                .contentShape(Capsule())
                .onTapGesture { link.notice = nil }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Dismisses")
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: n.id) {
                    guard n.done else { return }
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled, link.notice?.id == n.id { link.notice = nil }
                }
            }
        }
        .animation(.snappy(duration: 0.3), value: link.notice)
    }
}
