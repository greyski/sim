import AppKit
import SwiftUI

/// Classic Mode: an optional theme modeled on a classic desktop era (bright blue
/// title bars, beige windows, white boxes, serif chat text).
///
/// `shared` is the single source of truth. Setting `on` persists the choice
/// to `UserDefaults` and forces the whole app to the light (aqua) appearance,
/// so the system light/dark setting is ignored while Classic is active.
/// Views that read `on` (directly or through `Theme`) re-render on a toggle.
/// Main-actor only.
@MainActor
@Observable
final class Classic {
    static let shared = Classic()
    static let key = "classicMode"

    var on: Bool {
        didSet {
            guard on != oldValue else { return }
            UserDefaults.standard.set(on, forKey: Classic.key)
            apply()
        }
    }

    private init() {
        on = UserDefaults.standard.bool(forKey: Classic.key)
        apply()
    }

    /// Forces the light appearance while on.
    private func apply() {
        NSApp?.appearance = on ? NSAppearance(named: .aqua) : nil
    }

    // Classic palette.
    static let beige = Color(hex: 0xECE9D8)
    static let white = Color.white
    static let boxBorder = Color(hex: 0x7F9DB9)
    static let blue = Color(hex: 0x0A246A)
    static let selection = Color(hex: 0x316AC5)
    /// Your own screen name; the buddy's is `buddyBlue`.
    static let meRed = Color(hex: 0xCC0000)
    static let buddyBlue = Color(hex: 0x0000CC)
    /// Online buddy color.
    static let online = Color(hex: 0x1FA824)
    /// Solid title-bar blue.
    static let xpBlue = Color(hex: 0x0A5FD8)
    /// Message text font.
    static let chatFont = Font.custom("Times New Roman", size: 15)
}
