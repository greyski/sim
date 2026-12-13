import SwiftUI
import SIMCore

/// The app's own art (mascot and action icons), copied into the bundle at build time.
enum Art {
    static let coral = Color(red: 0xF4 / 255, green: 0xA4 / 255, blue: 0x8C / 255)

    @MainActor private static var cache: [String: Image] = [:]

    @MainActor static func image(_ name: String) -> Image? {
        if let i = cache[name] { return i }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Art"),
              let ui = UIImage(contentsOfFile: url.path) else { return nil }
        let i = Image(uiImage: ui)
        cache[name] = i
        return i
    }
}

/// A buddy icon on a rounded tile of the buddy's tint.
struct BuddyIcon: View {
    let icon: String
    let tint: Tint
    var size: CGFloat = 40
    /// Draws the tinted tile behind the art; off where a button already frames it.
    var tile = true

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(tint.color.opacity(tile ? 0.35 : 0))
            .overlay {
                if let i = IconCatalog.image(icon) {
                    Image(platformImage: i).resizable().interpolation(.high).scaledToFit().padding(size * 0.12)
                }
            }
            .frame(width: size, height: size)
    }
}

extension Wire.Buddy {
    var look: Tint { Tint.named(tint) ?? Tint.all[0] }
}
