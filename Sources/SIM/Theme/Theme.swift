import AppKit
import SIMCore
import SwiftUI

/// The app palette: brand orange, black, and grays.
/// Grays and role colors are computed so they follow light/dark and Classic Mode.
@MainActor
enum Theme {
    // MARK: Brand
    static let orange = Design.orange

    // MARK: Surfaces
    private static var c: Bool { Classic.shared.on }
    /// Window background.
    static var body: Color { c ? Classic.beige : Design.body }
    /// Lists, transcripts, and text fields.
    static var surface: Color { c ? Classic.white : Design.surface }
    /// Tool and status bars.
    static var band: Color { c ? Classic.beige : Design.band }
    /// Boxes over a wallpaper: the buddy icon and its status bubble.
    static var tile: Color { c ? Classic.white : band }
    static let seeThrough = Design.seeThrough
    static var border: Color { c ? Classic.boxBorder : Design.border }

    // MARK: Roles
    static var select: Color { c ? Classic.selection : Design.select }
    static var ink: Color { c ? .black : Design.ink }
    /// The user's own screen name.
    static var me: Color { c ? Classic.meRed : BuddyIconBook.shared.tint.color }
    /// The mascot's coral, so the wordmark matches it.
    static let brandText = Design.brandText
    static let accent = orange
}
