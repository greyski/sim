import AppKit
import SwiftUI

/// A named hue that colors one chat's IM window so side-by-side chats are
/// easy to tell apart.
///
/// All derived colors are dynamic: they resolve separately for light and dark
/// appearances, with saturation/lightness fixed per role and only the hue
/// varying. The accent is adjusted until it meets 4.5:1 contrast against the
/// tint's own surface. Assignment and persistence live in `Tints`.
struct Tint: Sendable {
    let name: String
    /// Hue in degrees.
    let hue: Double

    /// The palette. Blues are excluded so buddies never collide with the
    /// user's own screen-name color, and orange is reserved for the app.
    static let all: [Tint] = [
        Tint(name: "indigo", hue: 240), Tint(name: "plum", hue: 290), Tint(name: "rust", hue: 20),
        Tint(name: "forest", hue: 140), Tint(name: "wine", hue: 345), Tint(name: "olive", hue: 60),
        Tint(name: "violet", hue: 265), Tint(name: "amber", hue: 40),
    ]

    /// Accent text color: bright on dark windows, deep on light ones, with at
    /// least 4.5:1 contrast against `surface`.
    var color: Color { Color(nsColor: nsAccent) }

    /// Window background.
    var body: Color { dynamic((0.45, 0.12), (0.45, 0.94)) }
    /// Transcript and message-box fill.
    var surface: Color { dynamic((0.30, 0.16), (0.40, 0.985)) }
    /// Box borders.
    var border: Color { dynamic((0.35, 0.32), (0.35, 0.74)) }
    var nsBody: NSColor { nsDynamic((0.45, 0.12), (0.45, 0.94)) }
    /// `color` as an AppKit color.
    var nsAccent: NSColor {
        let (dark, light) = (Tint.readable(hue, 0.70, 0.72, dark: true), Tint.readable(hue, 0.65, 0.40, dark: false))
        return NSColor(name: nil) { a in
            a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    /// Steps lightness away from the surface until contrast reaches 4.5:1.
    private static func readable(_ h: Double, _ s: Double, _ l: Double, dark: Bool) -> NSColor {
        let bg = luminance(hsl(h, dark ? 0.30 : 0.40, dark ? 0.16 : 0.985))
        var l = l
        for _ in 0..<40 {
            let c = hsl(h, s, l), y = luminance(c)
            let ratio = (max(y, bg) + 0.05) / (min(y, bg) + 0.05)
            if ratio >= 4.5 { return c }
            l += dark ? 0.01 : -0.01
        }
        return hsl(h, s, l)
    }

    private static func luminance(_ c: NSColor) -> Double {
        func lin(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }

    private func dynamic(_ dark: (Double, Double), _ light: (Double, Double)) -> Color {
        Color(nsColor: nsDynamic(dark, light))
    }
    private func nsDynamic(_ dark: (Double, Double), _ light: (Double, Double)) -> NSColor {
        let hue = hue
        return NSColor(name: nil) { a in
            let d = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return Tint.hsl(hue, d ? dark.0 : light.0, d ? dark.1 : light.1)
        }
    }

    /// An sRGB color from hue (degrees), saturation, and lightness (0...1).
    static func hsl(_ h: Double, _ s: Double, _ l: Double) -> NSColor {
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
        return NSColor(srgbRed: r + m, green: g + m, blue: b + m, alpha: 1)
    }
}

/// Assigns and remembers each chat's `Tint`, keyed by session id.
///
/// A chat keeps its tint permanently once it has a session id. New picks
/// avoid the five most recently assigned tints so chats opened together
/// differ. State persists to `tints.json` in Application Support/SIM.
/// Main-actor only.
@MainActor
enum Tints {
    private struct Store: Codable { var bySession: [String: String] = [:]; var recent: [String] = [] }
    private static var store = load()

    private static let url = Paths.appSupport.appendingPathComponent("tints.json")

    private static func load() -> Store {
        guard let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Store.self, from: d) else { return Store() }
        return s
    }
    private static func save() {
        if let d = try? JSONEncoder().encode(store) { try? d.write(to: url, options: .atomic) }
    }
    private static func named(_ n: String) -> Tint? { Tint.all.first { $0.name == n } }

    /// The chat's saved tint, or a fresh pick (saved when `sessionId` is set).
    static func tint(for sessionId: String?) -> Tint {
        if let id = sessionId, let n = store.bySession[id], let t = named(n) { return t }
        let pool = Tint.all.filter { !store.recent.contains($0.name) }
        let t = (pool.isEmpty ? Tint.all : pool).randomElement()!
        store.recent = Array(([t.name] + store.recent).prefix(5))
        if let id = sessionId { store.bySession[id] = t.name }
        save()
        return t
    }

    /// The chat's saved tint, without picking one.
    static func saved(_ sessionId: String) -> Tint? { store.bySession[sessionId].flatMap(named) }

    /// Records the tint a chat started with once it has a session id.
    static func keep(_ t: Tint, for sessionId: String) {
        guard store.bySession[sessionId] != t.name else { return }
        store.bySession[sessionId] = t.name
        save()
    }
}
