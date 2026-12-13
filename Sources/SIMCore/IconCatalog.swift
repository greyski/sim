import Foundation
import SwiftUI
#if canImport(AppKit)
import AppKit
public typealias PlatformImage = NSImage
#else
import UIKit
public typealias PlatformImage = UIImage
#endif

/// The bundled Blobmoji buddy icons (Apache 2.0): catalog.tsv (id, group, name) plus
/// one PNG per id, in the app's Resources/BuddyIcons.
public enum IconCatalog {
    public struct Entry: Hashable, Sendable {
        public let id: String
        public let group: String
        public let name: String
    }

    public static let robot = "robot"

    /// The app bundle's copy, or the repo's when running tests from the package.
    public static let folder: URL? = {
        if let u = Bundle.main.url(forResource: "BuddyIcons", withExtension: nil) { return u }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../assets/buddy-icons").standardized
        return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
    }()

    /// Every icon, in emoji order.
    public static let entries: [Entry] = {
        guard let f = folder, let s = try? String(contentsOf: f.appendingPathComponent("catalog.tsv"), encoding: .utf8)
        else { return [] }
        return s.split(whereSeparator: \.isNewline).compactMap { line in
            let p = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return p.count >= 3 ? Entry(id: p[0], group: p[1], name: p[2]) : nil
        }
    }()

    public static let ids: [String] = entries.map(\.id)

    /// Category names in order.
    public static let groups: [String] = entries.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } }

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
        guard let f = folder else { return nil }
        #if canImport(AppKit)
        let i = NSImage(contentsOf: f.appendingPathComponent("\(id).png"))
        #else
        let i = UIImage(contentsOfFile: f.appendingPathComponent("\(id).png").path)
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
