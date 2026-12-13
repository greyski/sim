import AppKit
import SwiftUI

/// Observable store of buddy icons by session id, plus the person's own icon.
@MainActor
@Observable
final class BuddyIconBook {
    static let shared = BuddyIconBook()
    var icons: [String: String] = BuddyIcons.load()
    /// Each buddy's background pattern, when it isn't its own icon; empty for plain.
    var walls: [String: String] = BuddyIcons.loadWalls()
    var mine: String = UserDefaults.standard.string(forKey: "myIcon") ?? "sunglasses" {
        didSet { UserDefaults.standard.set(mine, forKey: "myIcon") }
    }
    /// The icon tiled behind your icon; empty for a plain color.
    var wallMotif: String = UserDefaults.standard.string(forKey: "myWallMotif") ?? "sparkles" {
        didSet { UserDefaults.standard.set(wallMotif, forKey: "myWallMotif") }
    }
    var wallColor: String = UserDefaults.standard.string(forKey: "myWallColor") ?? "sky" {
        didSet { UserDefaults.standard.set(wallColor, forKey: "myWallColor") }
    }
    /// Your profile color, which also themes your message box.
    var tint: Tint { WallColors.tint(wallColor) }
}

/// Buddy icons are Blobmoji images (Apache 2.0) bundled under Resources/BuddyIcons.
/// Every buddy starts as the robot; the person can change any of them.
@MainActor
enum BuddyIcons {
    typealias Entry = IconCatalog.Entry

    static let robot = IconCatalog.robot
    private static var book: BuddyIconBook { BuddyIconBook.shared }
    private static let url = Paths.appSupport.appendingPathComponent("buddyicons.json")

    nonisolated static var entries: [Entry] { IconCatalog.entries }
    nonisolated static var catalog: [String] { IconCatalog.ids }
    nonisolated static var groups: [String] { IconCatalog.groups }
    nonisolated static func filter(group: String, query: String) -> [Entry] { IconCatalog.filter(group: group, query: query) }
    static func image(_ id: String) -> NSImage? { IconCatalog.image(id) }

    private static let wallsURL = Paths.appSupport.appendingPathComponent("buddywalls.json")

    fileprivate static func loadWalls() -> [String: String] {
        guard let d = try? Data(contentsOf: wallsURL),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return m
    }

    /// The buddy's background pattern: its own icon unless one was picked.
    static func wall(for sessionId: String?) -> String {
        sessionId.flatMap { book.walls[$0] } ?? icon(for: sessionId)
    }

    static func setWall(_ id: String, for sessionId: String) {
        book.walls[sessionId] = id
        if let d = try? JSONEncoder().encode(book.walls) { try? d.write(to: wallsURL, options: .atomic) }
    }

    fileprivate static func load() -> [String: String] {
        guard let d = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return m
    }

    private static func save() {
        if let d = try? JSONEncoder().encode(book.icons) { try? d.write(to: url, options: .atomic) }
    }

    static func icon(for sessionId: String?) -> String {
        sessionId.flatMap { book.icons[$0] } ?? robot
    }

    static func set(_ id: String, for sessionId: String) {
        book.icons[sessionId] = id
        save()
    }
}
