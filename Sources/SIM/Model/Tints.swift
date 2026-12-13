import AppKit
import SwiftUI

/// Observable record of each chat's tint, so windows and rows recolor when it changes.
@MainActor
@Observable
final class TintBook {
    static let shared = TintBook()
    var bySession: [String: String]
    var recent: [String]

    private init() {
        let s = Tints.load()
        bySession = s.bySession
        recent = s.recent
    }
}

/// Assigns and remembers each chat's `Tint`. New picks skip the last five so
/// chats opened together differ; the person can change any of them.
@MainActor
enum Tints {
    fileprivate struct Store: Codable { var bySession: [String: String] = [:]; var recent: [String] = [] }
    private static var book: TintBook { TintBook.shared }

    private static let file = "tints.json"

    fileprivate static func load() -> Store { JSONFile.load(file) ?? Store() }
    private static func save() { JSONFile.save(Store(bySession: book.bySession, recent: book.recent), to: file) }

    /// A fresh pick is saved only when there's a session id.
    static func tint(for sessionId: String?) -> Tint {
        if let id = sessionId, let n = book.bySession[id], let t = Tint.named(n) { return t }
        let pool = Tint.all.filter { !book.recent.contains($0.name) }
        let t = (pool.isEmpty ? Tint.all : pool).randomElement()!
        book.recent = Array(([t.name] + book.recent).prefix(5))
        if let id = sessionId { book.bySession[id] = t.name }
        save()
        return t
    }

    static func saved(_ sessionId: String) -> Tint? { book.bySession[sessionId].flatMap(Tint.named) }

    static func keep(_ t: Tint, for sessionId: String) {
        guard book.bySession[sessionId] != t.name else { return }
        book.bySession[sessionId] = t.name
        save()
    }
}
