import AppKit
import SwiftUI

/// Observable store of buddy icons by session id, plus the person's own icon.
@MainActor
@Observable
final class BuddyIconBook {
    static let shared = BuddyIconBook()
    /// Icons the person picked.
    var icons: [String: String] = BuddyIcons.load()
    /// Icons picked to fit each chat's name; the person's own picks win.
    var auto: [String: String] = BuddyIcons.loadAuto()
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
/// Every buddy starts as the robot, gets an icon that fits once it has a screen name,
/// and the person can change any of them.
@MainActor
enum BuddyIcons {
    typealias Entry = IconCatalog.Entry

    static let robot = IconCatalog.robot
    private static var book: BuddyIconBook { BuddyIconBook.shared }
    private static let url = Paths.appSupport.appendingPathComponent("buddyicons.json")
    private static let autoURL = Paths.appSupport.appendingPathComponent("buddyicons-auto.json")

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

    fileprivate static func load() -> [String: String] { read(url) }
    fileprivate static func loadAuto() -> [String: String] { read(autoURL) }

    private static func read(_ url: URL) -> [String: String] {
        guard let d = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return m
    }

    private static func save() {
        if let d = try? JSONEncoder().encode(book.icons) { try? d.write(to: url, options: .atomic) }
    }

    static func icon(for sessionId: String?) -> String {
        sessionId.flatMap { book.icons[$0] ?? book.auto[$0] } ?? robot
    }

    /// Gives a newly named chat a fitting icon, once: the model's emoji if it's one we
    /// have, else the best keyword match for the title and screen name, preferring icons
    /// other buddies don't already wear. Never replaces an icon the person picked.
    static func autoPick(for sessionId: String, emoji: String?, title: String, name: String) {
        guard book.icons[sessionId] == nil, book.auto[sessionId] == nil else { return }
        let taken = Set(book.icons.values).union(book.auto.values)
        guard let id = emoji.flatMap(IconCatalog.id(forEmoji:))
                ?? IconTopics.pick(for: "\(title) \(name)", avoiding: taken) else { return }
        book.auto[sessionId] = id
        if let d = try? JSONEncoder().encode(book.auto) { try? d.write(to: autoURL, options: .atomic) }
    }

    /// Fits icons to named chats that are still the robot, from their titles and
    /// screen names; no model calls.
    static func backfill(_ buddies: [(id: String, title: String)]) {
        for b in buddies where book.icons[b.id] == nil && book.auto[b.id] == nil {
            guard let name = ScreenNames.name(for: b.id) else { continue }
            autoPick(for: b.id, emoji: nil, title: b.title, name: name)
        }
    }

    static func set(_ id: String, for sessionId: String) {
        book.icons[sessionId] = id
        save()
    }
}
