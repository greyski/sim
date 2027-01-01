import Foundation
import SwiftUI
#if canImport(AppKit)
import AppKit
public typealias PlatformImage = NSImage
#else
import UIKit
public typealias PlatformImage = UIImage
#endif

/// The bundled Blobmoji buddy icons (Apache 2.0): catalog.tsv (id, group, name, codepoints)
/// plus one PNG per id, in the app's Resources/BuddyIcons.
public enum IconCatalog {
    public struct Entry: Hashable, Sendable {
        public let id: String
        public let group: String
        public let name: String
        /// Lowercase hex scalars joined by "_", variation selectors dropped ("1f6fb").
        public let codepoints: String
    }

    public static let robot = "robot"
    /// Beside every buddy in the Buddy List, whatever its agent.
    public static let person = "bust_in_silhouette"

    /// The figure beside a buddy in the Buddy List: the robot for a buddy someone
    /// invited, else the person.
    public static func rowMark(invited: Bool) -> String { invited ? robot : person }

    /// The app bundle's copy (an extension reads its containing app's), or the
    /// repo's when running tests from the package.
    public static let folder: URL? = {
        if let u = Bundle.main.url(forResource: "BuddyIcons", withExtension: nil) { return u }
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        if let u = Bundle(url: app)?.url(forResource: "BuddyIcons", withExtension: nil) { return u }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../assets/buddy-icons").standardized
        return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
    }()

    /// An icon's PNG file.
    public static func file(_ id: String) -> URL? {
        folder.map { $0.appendingPathComponent(id + ".png") }
    }

    /// Every icon, in emoji order.
    public static let entries: [Entry] = {
        guard let f = folder, let s = try? String(contentsOf: f.appendingPathComponent("catalog.tsv"), encoding: .utf8)
        else { return [] }
        return s.split(whereSeparator: \.isNewline).compactMap { line in
            let p = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return p.count >= 3 ? Entry(id: p[0], group: p[1], name: p[2], codepoints: p.count > 3 ? p[3] : "") : nil
        }
    }()

    public static let ids: [String] = entries.map(\.id)
    private static let idSet = Set(ids)

    /// Whether `id` names an icon in the catalog.
    public static func contains(_ id: String) -> Bool { idSet.contains(id) }

    /// Category names in order.
    public static let groups: [String] = entries.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } }

    /// An SF Symbol for each category, for category tabs.
    public static let groupSymbols: [String: String] = [
        "Smileys & Emotion": "face.smiling", "People & Body": "hand.wave", "Animals & Nature": "pawprint",
        "Food & Drink": "fork.knife", "Travel & Places": "car", "Activities": "soccerball",
        "Objects": "lightbulb", "Symbols": "heart",
    ]

    public static func symbol(forGroup group: String) -> String { groupSymbols[group] ?? "square.grid.2x2" }

    private static let byCodepoints: [String: String] = entries.reduce(into: [:]) { m, e in
        let key = e.codepoints.split(separator: "_").compactMap { UInt32($0, radix: 16) }.map { String($0, radix: 16) }.joined(separator: "_")
        if !key.isEmpty, m[key] == nil { m[key] = e.id }
    }

    /// The icon for an emoji, ignoring variation selectors and skin tones. Gendered
    /// people become the neutral person ("woman astronaut" is "astronaut"); a sequence
    /// still without an icon falls back to its parts, last first.
    public static func id(forEmoji emoji: String) -> String? {
        let scalars = emoji.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.map(\.value)
            .filter { $0 != 0xFE0F && $0 != 0xFE0E && !(0x1F3FB...0x1F3FF).contains($0) }
        guard !scalars.isEmpty else { return nil }
        func key(_ parts: [[UInt32]]) -> String {
            parts.map { $0.map { String($0, radix: 16) }.joined(separator: "_") }.joined(separator: "_200d_")
        }
        let parts = scalars.split(separator: 0x200D, omittingEmptySubsequences: true).map(Array.init)
        if let id = byCodepoints[key(parts)] { return id }
        let genders: Set<UInt32> = [0x2640, 0x2642]
        let neutral = parts.filter { $0 != [0x2640] && $0 != [0x2642] }
            .map { $0.map { $0 == 0x1F468 || $0 == 0x1F469 ? 0x1F9D1 : $0 } }
        if !neutral.isEmpty, let id = byCodepoints[key(neutral)] { return id }
        let people: Set<UInt32> = genders.union([0x1F468, 0x1F469, 0x1F9D1])
        for p in parts.reversed() where parts.count > 1 && !(p.count == 1 && people.contains(p[0])) {
            if let id = byCodepoints[key([p])] { return id }
        }
        return nil
    }

    /// Entries in a group, or matching every word of `query` when it isn't empty.
    public static func filter(group: String, query: String) -> [Entry] {
        let words = query.lowercased().split(separator: " ")
        if words.isEmpty { return entries.filter { $0.group == group } }
        return entries.filter { e in
            let hay = e.name.lowercased() + " " + e.id.replacingOccurrences(of: "_", with: " ")
            return words.allSatisfy { hay.contains($0) }
        }
    }

    @MainActor private static var cache: [String: PlatformImage] = [:]

    @MainActor public static func image(_ id: String) -> PlatformImage? {
        if let i = cache[id] { return i }
        guard let f = file(id) else { return nil }
        #if canImport(AppKit)
        let i = NSImage(contentsOf: f)
        #else
        let i = UIImage(contentsOfFile: f.path)
        #endif
        if let i { cache[id] = i }
        return i
    }
}

extension Image {
    public init(platformImage: PlatformImage) {
        #if canImport(AppKit)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}
