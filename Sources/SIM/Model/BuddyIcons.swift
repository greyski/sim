import AppKit
import SwiftUI

/// Observable store of buddy icons by session id, plus the person's own icon.
@MainActor
@Observable
final class BuddyIconBook {
    static let shared = BuddyIconBook()
    var icons: [String: String] = BuddyIcons.load()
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
}

/// Buddy icons are Blobmoji images (Apache 2.0) bundled under Resources/BuddyIcons.
/// The agent picks one per chat after naming it; the person can change either side.
@MainActor
enum BuddyIcons {
    private static var book: BuddyIconBook { BuddyIconBook.shared }
    private static var asking: Set<String> = []
    private static let url = Paths.appSupport.appendingPathComponent("buddyicons.json")

    /// The app bundle's copy, or the repo's when running tests from the package.
    nonisolated static let folder: URL? = {
        if let u = Bundle.main.url(forResource: "BuddyIcons", withExtension: nil) { return u }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../assets/buddy-icons").standardized
        return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
    }()

    /// Every icon id, in picker order.
    nonisolated static let catalog: [String] = {
        guard let f = folder, let s = try? String(contentsOf: f.appendingPathComponent("catalog.txt"), encoding: .utf8)
        else { return [] }
        return s.split(whereSeparator: \.isNewline).map(String.init)
    }()

    private static var cache: [String: NSImage] = [:]

    static func image(_ id: String) -> NSImage? {
        if let i = cache[id] { return i }
        guard let f = folder, let i = NSImage(contentsOf: f.appendingPathComponent("\(id).png")) else { return nil }
        cache[id] = i
        return i
    }

    fileprivate static func load() -> [String: String] {
        guard let d = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return m
    }

    private static func save() {
        if let d = try? JSONEncoder().encode(book.icons) { try? d.write(to: url, options: .atomic) }
    }

    /// The chat's icon, or a stand-in picked from its name until one is chosen.
    static func icon(for sessionId: String?, name: String) -> String {
        if let s = sessionId, let i = book.icons[s] { return i }
        return fallback(name)
    }

    nonisolated static func fallback(_ name: String) -> String {
        guard !catalog.isEmpty else { return "" }
        let h = name.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return catalog[Int(h % UInt32(catalog.count))]
    }

    /// The person's choice; always wins over the agent's.
    static func set(_ id: String, for sessionId: String) {
        book.icons[sessionId] = id
        save()
    }

    /// Asks the agent for an icon that fits the name, once per chat.
    static func make(for sessionId: String, name: String, topic: String) async {
        guard book.icons[sessionId] == nil, !asking.contains(sessionId), !catalog.isEmpty else { return }
        asking.insert(sessionId)
        defer { asking.remove(sessionId) }
        let raw = await OneShot.ask(system: system, input: "Screen name: \(name)\nChat: \(topic.prefix(600))")
        guard book.icons[sessionId] == nil else { return }
        book.icons[sessionId] = valid(raw) ?? fallback(name)
        save()
    }

    nonisolated static func valid(_ raw: String?) -> String? {
        let id = (raw ?? "").split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: CharacterSet(charactersIn: " \"'`.")).lowercased() ?? ""
        return catalog.contains(id) ? id : nil
    }

    private static var system: String {
        """
        You pick a buddy icon for a late-1990s instant-messenger buddy. The icon should suit the buddy's \
        screen name and what the chat is about, the way a teenager would pick one: a pun, a mascot, or \
        a mood. For example, a truck haggler might be pickup_truck or money_bag, a recipe helper pizza or \
        cake, a code helper nerd or laptop. Reply with exactly one id from this list and nothing else: \
        \(catalog.joined(separator: " "))
        """
    }
}
