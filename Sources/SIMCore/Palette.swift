import SwiftUI
#if canImport(AppKit)
import AppKit
public typealias PlatformColor = NSColor
#else
import UIKit
public typealias PlatformColor = UIColor
#endif

/// A hue that colors one chat so side-by-side chats are easy to tell apart.
/// Colors adapt to light and dark mode.
public struct Tint: Sendable, Hashable {
    public let name: String
    /// Degrees.
    public let hue: Double
    /// No color at all, for a gray profile.
    public var gray = false

    public init(name: String, hue: Double, gray: Bool = false) {
        self.name = name
        self.hue = hue
        self.gray = gray
    }

    /// No blues (the user's own screen-name color) and no orange (the app's).
    public static let all: [Tint] = [
        Tint(name: "indigo", hue: 240), Tint(name: "plum", hue: 290), Tint(name: "rust", hue: 20),
        Tint(name: "forest", hue: 140), Tint(name: "wine", hue: 345), Tint(name: "olive", hue: 60),
        Tint(name: "violet", hue: 265), Tint(name: "amber", hue: 40),
    ]

    public static func named(_ n: String) -> Tint? { all.first { $0.name == n } }

    /// Accent text, at least 4.5:1 against `surface`.
    public var color: Color { Color(platformAccent) }
    /// Window background.
    public var body: Color { Color(platformDynamic((0.45, 0.12), (0.45, 0.94))) }
    /// Transcript and message-box fill.
    public var surface: Color { Color(platformDynamic((0.30, 0.16), (0.40, 0.985))) }
    /// Box borders.
    public var border: Color { Color(platformDynamic((0.35, 0.32), (0.35, 0.74))) }

    public var platformBody: PlatformColor { platformDynamic((0.45, 0.12), (0.45, 0.94)) }
    public var platformAccent: PlatformColor {
        let k = gray ? 0.0 : 1.0
        let dark = Tint.readable(hue, 0.70 * k, 0.72, dark: true)
        let light = Tint.readable(hue, 0.65 * k, 0.40, dark: false)
        return Tint.dynamic(dark: dark, light: light)
    }

    private func platformDynamic(_ dark: (Double, Double), _ light: (Double, Double)) -> PlatformColor {
        let k = gray ? 0.0 : 1.0
        return Tint.dynamic(dark: Tint.hsl(hue, dark.0 * k, dark.1), light: Tint.hsl(hue, light.0 * k, light.1))
    }

    private static func dynamic(dark: PlatformColor, light: PlatformColor) -> PlatformColor {
        #if canImport(AppKit)
        NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
        #else
        UIColor { t in t.userInterfaceStyle == .dark ? dark : light }
        #endif
    }

    /// Steps lightness away from the surface until contrast reaches 4.5:1.
    private static func readable(_ h: Double, _ s: Double, _ l: Double, dark: Bool) -> PlatformColor {
        let bg = luminance(rgb(h, dark ? 0.30 : 0.40, dark ? 0.16 : 0.985))
        var l = l
        for _ in 0..<40 {
            let y = luminance(rgb(h, s, l))
            if (max(y, bg) + 0.05) / (min(y, bg) + 0.05) >= 4.5 { break }
            l += dark ? 0.01 : -0.01
        }
        return hsl(h, s, l)
    }

    private static func luminance(_ c: (Double, Double, Double)) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.0) + 0.7152 * lin(c.1) + 0.0722 * lin(c.2)
    }

    /// Hue in degrees; saturation and lightness in 0...1.
    public static func hsl(_ h: Double, _ s: Double, _ l: Double) -> PlatformColor {
        let (r, g, b) = rgb(h, s, l)
        #if canImport(AppKit)
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
        #else
        return UIColor(red: r, green: g, blue: b, alpha: 1)
        #endif
    }

    static func rgb(_ h: Double, _ s: Double, _ l: Double) -> (Double, Double, Double) {
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        let (r, g, b): (Double, Double, Double)
        switch Int(h / 60) % 6 {
        case 0: (r, g, b) = (c, x, 0)
        case 1: (r, g, b) = (x, c, 0)
        case 2: (r, g, b) = (0, c, x)
        case 3: (r, g, b) = (0, x, c)
        case 4: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return (r + m, g + m, b + m)
    }
}

/// Background colors for icon wallpapers, by name.
public enum WallColors {
    public static let all: [(name: String, hue: Double)] = [
        ("sky", 205), ("mint", 150), ("lemon", 52), ("peach", 25),
        ("rose", 340), ("lilac", 270), ("gray", -1),
    ]

    public static func hue(_ name: String) -> Double { all.first { $0.name == name }?.hue ?? 205 }

    /// A profile color as a tint, for theming the person's own message box.
    public static func tint(_ name: String) -> Tint {
        let h = hue(name)
        return Tint(name: name, hue: max(h, 0), gray: h < 0)
    }
}
