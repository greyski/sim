import SwiftUI

public extension View {
    /// A frosted rounded tile behind the view: Liquid Glass where the OS has it,
    /// a blur material before that. `clear` is the see-through variant, meant for
    /// bold content over a busy background.
    @ViewBuilder func glassTile(radius: CGFloat, clear: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, iOS 26, *) {
            glassEffect(clear ? .clear : .regular, in: shape)
        } else {
            background(clear ? .ultraThinMaterial : .thinMaterial, in: shape)
        }
    }
}
