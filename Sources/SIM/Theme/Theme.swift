import AppKit
import SwiftUI

/// The app palette: brand orange, black, and grays.
/// Grays and role colors are computed so they follow light/dark and Classic Mode.
@MainActor
enum Theme {
    // MARK: Brand
    static let orange = Color(hex: 0xD97757)
    static let orangeLight = Color(hex: 0xF0A68C)
    static let orangeDark = Color(hex: 0xB95232)
    static let charcoal = Color(hex: 0x2A2A2A)
    static let black = Color(hex: 0x161616)

    // MARK: Surfaces
    private static var c: Bool { Classic.shared.on }
    /// Window background.
    static var body: Color { c ? Classic.beige : Color(light: 0xECECEC, dark: 0x1C1C1C) }
    /// Lists, transcripts, and text fields.
    static var surface: Color { c ? Classic.white : Color(light: 0xFFFFFF, dark: 0x242424) }
    /// Tool and status bars.
    static var band: Color { c ? Classic.beige : Color(light: 0xE2E2E2, dark: 0x2A2A2A) }
    /// Boxes over a wallpaper: the buddy icon and its status bubble.
    static var tile: Color { c ? Classic.white : band }
    static var border: Color { c ? Classic.boxBorder : Color(light: 0xA8A8A8, dark: 0x3C3C3C) }

    // MARK: Roles
    /// Tint and selection.
    static var select: Color { c ? Classic.selection : Color(light: 0xB95232, dark: 0xD97757) }
    /// Group headers.
    static var ink: Color { c ? .black : Color(light: 0x161616, dark: 0xEDEDED) }
    static var barIcon: Color { c ? .black : Color(light: 0xB95232, dark: 0xE8957A) }
    /// Primary actions such as Sign On and Send.
    static let go = orange
    /// The user's own screen name.
    static var me: Color { c ? Classic.meRed : Color(light: 0x1F7A99, dark: 0x6BC1DE) }
    /// The mascot's coral (assets/mascot/make_critter.py), so the wordmark matches it.
    static let brandText = Color(light: 0xF4A48C, dark: 0xF4A48C)
    static let accent = orange

}

extension Color {
    /// A color with separate light- and dark-appearance values.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    /// An sRGB color from `0xRRGGBB`.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
