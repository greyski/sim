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

    private static let url = Paths.appSupport.appendingPathComponent("tints.json")

    fileprivate static func load() -> Store {
        guard let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Store.self, from: d) else { return Store() }
        return s
    }
    private static func save() {
        let s = Store(bySession: book.bySession, recent: book.recent)
        if let d = try? JSONEncoder().encode(s) { try? d.write(to: url, options: .atomic) }
    }
    static func named(_ n: String) -> Tint? { Tint.named(n) }

    /// A fresh pick is saved only when there's a session id.
    static func tint(for sessionId: String?) -> Tint {
        if let id = sessionId, let n = book.bySession[id], let t = named(n) { return t }
        let pool = Tint.all.filter { !book.recent.contains($0.name) }
        let t = (pool.isEmpty ? Tint.all : pool).randomElement()!
        book.recent = Array(([t.name] + book.recent).prefix(5))
        if let id = sessionId { book.bySession[id] = t.name }
        save()
        return t
    }

    static func saved(_ sessionId: String) -> Tint? { book.bySession[sessionId].flatMap(named) }

    static func keep(_ t: Tint, for sessionId: String) {
        guard book.bySession[sessionId] != t.name else { return }
        book.bySession[sessionId] = t.name
        save()
    }
}
