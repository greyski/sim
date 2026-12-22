import SwiftUI
#if canImport(AppKit)
import AppKit
public typealias PlatformColor = NSColor
#else
import UIKit
public typealias PlatformColor = UIColor
#endif

/// A profile color: it themes a chat or the person's own look, and names them in the transcript.
/// Colors adapt to light and dark mode.
public struct Tint: Sendable, Hashable {
    public let name: String
    /// Degrees.
    public let hue: Double

    public init(name: String, hue: Double) {
        self.name = name
        self.hue = hue
    }

    /// Every color, around the wheel. The person and their buddies choose from the same set.
    public static let all: [Tint] = [
        Tint(name: "rust", hue: 20), Tint(name: "amber", hue: 40), Tint(name: "olive", hue: 60),
        Tint(name: "lime", hue: 100), Tint(name: "forest", hue: 140), Tint(name: "teal", hue: 175),
        Tint(name: "sky", hue: 205), Tint(name: "indigo", hue: 240), Tint(name: "violet", hue: 265),
        Tint(name: "plum", hue: 290), Tint(name: "pink", hue: 320), Tint(name: "wine", hue: 345),
    ]

    public static let sky = Tint(name: "sky", hue: 205)
    /// The app's own color, for the Buddy List; not offered for buddies.
    public static let coral = Tint(name: "coral", hue: 14)

    /// Names from older versions that now map to the nearest color.
    private static let renamed = ["peach": "rust", "lemon": "olive", "mint": "forest",
                                  "lilac": "violet", "rose": "wine", "gray": "sky"]

    public static func named(_ n: String) -> Tint? {
        let n = renamed[n] ?? n
        return all.first { $0.name == n }
    }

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
        let dark = Tint.readable(hue, 0.70, 0.72, dark: true)
        let light = Tint.readable(hue, 0.65, 0.40, dark: false)
        return Tint.dynamic(dark: dark, light: light)
    }

    private func platformDynamic(_ dark: (Double, Double), _ light: (Double, Double)) -> PlatformColor {
        Tint.dynamic(dark: Tint.hsl(hue, dark.0, dark.1), light: Tint.hsl(hue, light.0, light.1))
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
