import AppKit
import SIMCore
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

    static let beige = Design.Classic.beige
    static let white = Design.Classic.white
    static let boxBorder = Design.Classic.boxBorder
    static let blue = Design.Classic.blue
    static let selection = Design.Classic.selection
    static let meRed = Design.Classic.meRed
    static let buddyBlue = Design.Classic.buddyBlue
    static let online = Design.Classic.online
    static let xpBlue = Design.Classic.xpBlue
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
