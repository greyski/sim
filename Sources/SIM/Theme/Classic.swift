import AppKit
import SwiftUI

/// Classic Mode: an optional retro theme (blue title bars, beige windows, serif chat text).
/// Turning it on persists the choice and forces the light appearance app-wide.
@MainActor
@Observable
final class Classic {
    static let shared = Classic()
    static let key = "classicMode"

    var on: Bool {
        didSet {
            guard on != oldValue else { return }
            Paths.defaults.set(on, forKey: Classic.key)
            apply()
        }
    }

    private init() {
        on = Paths.defaults.bool(forKey: Classic.key)
        apply()
    }

    /// Forces the light appearance while on.
    private func apply() {
        NSApp?.appearance = on ? NSAppearance(named: .aqua) : nil
    }

    static let beige = Color(hex: 0xECE9D8)
    static let white = Color.white
    static let boxBorder = Color(hex: 0x7F9DB9)
    static let blue = Color(hex: 0x0A246A)
    static let selection = Color(hex: 0x316AC5)
    /// Your own screen name; the buddy's is `buddyBlue`.
    static let meRed = Color(hex: 0xCC0000)
    static let buddyBlue = Color(hex: 0x0000CC)
    static let online = Color(hex: 0x1FA824)
    /// Solid title-bar blue.
    static let xpBlue = Color(hex: 0x0A5FD8)
}

extension View {
    /// A box that's white with a thin blue border in Classic Mode, and otherwise
    /// `fill` with rounded corners and an optional `border`. Content is clipped to the box.
    func classicBox(fill: Color = .clear, radius: CGFloat = 0, border: Color? = nil) -> some View {
        let classic = Classic.shared.on
        let shape = RoundedRectangle(cornerRadius: classic ? 0 : radius)
        return background(classic ? Classic.white : fill, in: shape)
            .clipShape(shape)
            .overlay {
                if classic {
                    Rectangle().strokeBorder(Classic.boxBorder, lineWidth: 1)
                } else if let border {
                    shape.strokeBorder(border, lineWidth: 1)
                }
            }
    }
}
