import SwiftUI

/// Background colors for icon wallpapers, by name.
enum WallColors {
    static let all: [(name: String, hue: Double)] = [
        ("sky", 205), ("mint", 150), ("lemon", 52), ("peach", 25),
        ("rose", 340), ("lilac", 270), ("gray", -1),
    ]

    static func hue(_ name: String) -> Double { all.first { $0.name == name }?.hue ?? 205 }
}

/// A buddy-icon wallpaper: one icon, small and faded, tiled on a soft color.
/// `hue` in degrees; negative for gray.
struct Wallpaper: View {
    let motif: String
    let hue: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark && !Classic.shared.on
        let h = max(hue, 0) / 360
        let gray = hue < 0
        let base = Color(hue: h, saturation: gray ? 0 : (dark ? 0.45 : 0.2), brightness: dark ? 0.26 : 0.97)
        let ink = Color(hue: h, saturation: gray ? 0 : (dark ? 0.5 : 0.45), brightness: dark ? 0.42 : 0.8)
        let image = motif.isEmpty ? nil : BuddyIcons.image(motif)
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            guard let image else { return }
            let tile = ctx.resolve(Image(nsImage: image))
            let step: CGFloat = 26, side: CGFloat = 15
            // One-color silhouettes: draw the tiles, then paint over them only.
            ctx.drawLayer { layer in
                // Centered on the column, with rows starting off the left edge so
                // tiles clip evenly on both sides.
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

/// The column at the side of an IM window: a wallpaper with a buddy icon at the top.
struct IconColumn: View {
    let icon: String
    let motif: String
    let hue: Double
    let help: String
    var choose: ((String) -> Void)?
    var tap: (() -> Void)?

    var body: some View {
        let classic = Classic.shared.on
        ZStack(alignment: .top) {
            Wallpaper(motif: motif, hue: hue)
            BuddyIconView(id: icon, help: help, choose: choose, tap: tap).padding(6)
        }
        .frame(width: BuddyIconView.size + 12)
        .frame(maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: classic ? 0 : 10))
        .overlay {
            if classic { Rectangle().strokeBorder(Classic.boxBorder, lineWidth: 1) }
        }
    }
}
