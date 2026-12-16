import SwiftUI

/// A buddy icon drawn in one color, like the wallpaper tiles. Shows nothing
/// for an unknown icon.
public struct Silhouette: View {
    let icon: String
    let color: Color
    let size: CGFloat

    public init(icon: String, color: Color, size: CGFloat) {
        self.icon = icon
        self.color = color
        self.size = size
    }

    public var body: some View {
        Group {
            if let image = IconCatalog.image(icon) {
                Image(platformImage: image)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
    }
}
