import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// The design language both apps share: brand colors, grays and the Classic Mode
/// palette. Platform code picks from here rather than defining its own values.
public enum Design {
    // MARK: Brand
    public static let orange = Color(hex: 0xD97757)
    /// The mascot's coral, for the wordmark and the app's own tint.
    public static let brandText = Color(hex: 0xF4A48C)

    // MARK: Grays
    /// Window background.
    public static let body = Color(light: 0xECECEC, dark: 0x1C1C1C)
    /// Lists, transcripts and text fields.
    public static let surface = Color(light: 0xFFFFFF, dark: 0x242424)
    /// Tool and status bars, and boxes over a buddy's wallpaper.
    public static let band = Color(light: 0xE2E2E2, dark: 0x2A2A2A)
    public static let border = Color(light: 0xA8A8A8, dark: 0x3C3C3C)
    /// Text.
    public static let ink = Color(light: 0x161616, dark: 0xEDEDED)
    public static let select = Color(light: 0xB95232, dark: 0xD97757)
    /// How opaque boxes over a buddy's wallpaper are, so its pattern shows faintly through.
    public static let seeThrough = 0.82

    /// The retro theme: blue title bars, beige windows, white boxes with blue borders.
    public enum Classic {
        public static let beige = Color(hex: 0xECE9D8)
        public static let white = Color.white
        public static let boxBorder = Color(hex: 0x7F9DB9)
        public static let blue = Color(hex: 0x0A246A)
        public static let selection = Color(hex: 0x316AC5)
        /// Your own screen name; the buddy's is `buddyBlue`.
        public static let meRed = Color(hex: 0xCC0000)
        public static let buddyBlue = Color(hex: 0x0000CC)
        public static let online = Color(hex: 0x1FA824)
        /// Solid title-bar blue.
        public static let xpBlue = Color(hex: 0x0A5FD8)
    }
}

extension Color {
    /// An sRGB color from `0xRRGGBB`.
    public init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// A color with separate light- and dark-appearance values.
    public init(light: UInt32, dark: UInt32) {
        func make(_ hex: UInt32) -> PlatformColor {
            let r = CGFloat((hex >> 16) & 0xFF) / 255, g = CGFloat((hex >> 8) & 0xFF) / 255, b = CGFloat(hex & 0xFF) / 255
            #if canImport(AppKit)
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
            #else
            return UIColor(red: r, green: g, blue: b, alpha: 1)
            #endif
        }
        let l = make(light), d = make(dark)
        #if canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? d : l })
        #else
        self.init(uiColor: UIColor { t in t.userInterfaceStyle == .dark ? d : l })
        #endif
    }
}
