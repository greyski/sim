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
    var tint: Tint {
        let h = WallColors.hue(wallColor)
        return Tint(name: wallColor, hue: max(h, 0), gray: h < 0)
    }
}

/// Buddy icons are Blobmoji images (Apache 2.0) bundled under Resources/BuddyIcons.
/// Every buddy starts as the robot; the person can change any of them.
@MainActor
enum BuddyIcons {
    struct Entry: Hashable, Sendable {
        let id: String
        let group: String
        let name: String
    }

    static let robot = "robot"
    private static var book: BuddyIconBook { BuddyIconBook.shared }
    private static let url = Paths.appSupport.appendingPathComponent("buddyicons.json")

    /// The app bundle's copy, or the repo's when running tests from the package.
    nonisolated static let folder: URL? = {
        if let u = Bundle.main.url(forResource: "BuddyIcons", withExtension: nil) { return u }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../assets/buddy-icons").standardized
        return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
    }()

    /// Every icon, in emoji order, from catalog.tsv (id, group, name).
    nonisolated static let entries: [Entry] = {
        guard let f = folder, let s = try? String(contentsOf: f.appendingPathComponent("catalog.tsv"), encoding: .utf8)
        else { return [] }
        return s.split(whereSeparator: \.isNewline).compactMap { line in
            let p = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return p.count >= 3 ? Entry(id: p[0], group: p[1], name: p[2]) : nil
        }
    }()

    nonisolated static let catalog: [String] = entries.map(\.id)

    /// Category names in order.
    nonisolated static let groups: [String] = entries.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } }

    /// Entries in a group, or matching every word of `query` when it isn't empty.
    nonisolated static func filter(group: String, query: String) -> [Entry] {
        let words = query.lowercased().split(separator: " ")
        if words.isEmpty { return entries.filter { $0.group == group } }
        return entries.filter { e in
            let hay = e.name.lowercased() + " " + e.id.replacingOccurrences(of: "_", with: " ")
            return words.allSatisfy { hay.contains($0) }
        }
    }

    private static var cache: [String: NSImage] = [:]

    static func image(_ id: String) -> NSImage? {
        if let i = cache[id] { return i }
        guard let f = folder, let i = NSImage(contentsOf: f.appendingPathComponent("\(id).png")) else { return nil }
        cache[id] = i
        return i
    }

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
