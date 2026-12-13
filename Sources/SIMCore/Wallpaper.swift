import SwiftUI

/// A buddy-icon wallpaper: one icon as a one-color silhouette, tiled on a soft
/// color. `hue` in degrees, negative for gray. `light` forces the light colors.
public struct Wallpaper: View {
    let motif: String
    let hue: Double
    let light: Bool
    @Environment(\.colorScheme) private var scheme

    public init(motif: String, hue: Double, light: Bool = false) {
        self.motif = motif
        self.hue = hue
        self.light = light
    }

    public var body: some View {
        let dark = scheme == .dark && !light
        let h = max(hue, 0) / 360
        let gray = hue < 0
        let base = Color(hue: h, saturation: gray ? 0 : (dark ? 0.45 : 0.2), brightness: dark ? 0.26 : 0.97)
        let ink = Color(hue: h, saturation: gray ? 0 : (dark ? 0.5 : 0.45), brightness: dark ? 0.42 : 0.8)
        let image = motif.isEmpty ? nil : IconCatalog.image(motif)
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            guard let image else { return }
            let tile = ctx.resolve(Image(platformImage: image))
            let step: CGFloat = 26, side: CGFloat = 15
            // One-color silhouettes: draw the tiles, then paint over them only.
            ctx.drawLayer { layer in
                // Centered, with rows starting off the left edge so tiles clip evenly.
                let center = (size.width - side) / 2
                let first = center - (center / step).rounded(.up) * step
                var row = 0
                var y: CGFloat = 5
                while y < size.height {
                    var x = first + (row % 2 == 0 ? 0 : step / 2) - step
                    while x < size.width {
                        layer.draw(tile, in: CGRect(x: x, y: y, width: side, height: side))
                        x += step
                    }
                    y += step * 0.85
                    row += 1
                }
                layer.blendMode = .sourceAtop
                layer.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ink))
            }
        }
    }
}
