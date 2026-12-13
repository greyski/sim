import SwiftUI

public extension View {
    /// A frosted rounded tile behind the view: Liquid Glass where the OS has it,
    /// a blur material before that.
    @ViewBuilder func glassTile(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, iOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }
}
