import SwiftUI

/// The column at the side of an IM window: a wallpaper with a buddy icon at the top.
struct IconColumn: View {
    let icon: String
    let motif: String
    let hue: Double
    let help: String
    var sessionId: String?
    var tap: (() -> Void)?

    var body: some View {
        let classic = Classic.shared.on
        ZStack(alignment: .top) {
            Wallpaper(motif: motif, hue: hue, light: Classic.shared.on)
            BuddyIconView(id: icon, help: help, sessionId: sessionId, tap: tap).padding(6)
        }
        .frame(width: BuddyIconView.size + 12)
        .frame(maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: classic ? 0 : 10))
        .overlay {
            if classic { Rectangle().strokeBorder(Classic.boxBorder, lineWidth: 1) }
        }
    }
}
