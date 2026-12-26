import Foundation
import Observation
import SIMCore

/// Each agent's default model and each chat's override, by session id.
/// An empty default means the agent CLI's own default.
@MainActor
@Observable
final class ModelBook {
    static let shared = ModelBook()
    var fallback: [BackendID: String] = Models.loadDefaults()
    var bySession: [String: String] = Models.load()
}

@MainActor
enum Models {
    private static var book: ModelBook { ModelBook.shared }
    private static let file = "models.json"

    static func defaultKey(for agent: BackendID) -> String { "defaultModel.\(agent.rawValue)" }

    fileprivate static func load() -> [String: String] { JSONFile.load(file) ?? [:] }
    private static func save() { JSONFile.save(book.bySession, to: file) }

    fileprivate static func loadDefaults() -> [BackendID: String] {
        // Before defaults were per agent, there was one and it was Claude's.
        if let old = Paths.defaults.string(forKey: "defaultModel") {
            Paths.defaults.set(old, forKey: defaultKey(for: .claude))
            Paths.defaults.removeObject(forKey: "defaultModel")
        }
        var out: [BackendID: String] = [:]
        for a in Backends.all { out[a.id] = Paths.defaults.string(forKey: defaultKey(for: a.id)) ?? "" }
        return out
    }

    /// The alias to run: the chat's pick, else the default; nil for the CLI's default.
    nonisolated static func resolve(override: String?, fallback: String?) -> String? {
        for pick in [override, fallback] {
            if let pick, !pick.isEmpty { return pick }
        }
        return nil
    }

    /// An alias as the agent names it in menus, like "Sonnet".
    nonisolated static func label(_ alias: String?, on agent: any AgentBackend) -> String {
        agent.models.first { $0.alias == alias }?.label ?? alias ?? "Default"
    }

    static func fallback(for agent: BackendID) -> String? {
        book.fallback[agent].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Every open chat on the agent without its own pick switches over.
    static func setDefault(_ alias: String, for agent: BackendID) {
        guard alias != (book.fallback[agent] ?? "") else { return }
        book.fallback[agent] = alias
        Paths.defaults.set(alias, forKey: defaultKey(for: agent))
        Chat.defaultModelChanged(on: agent)
    }

    static func override(for sessionId: String?) -> String? {
        sessionId.flatMap { book.bySession[$0] }
    }

    /// Nil goes back to the default.
    static func keep(_ alias: String?, for sessionId: String) {
        guard book.bySession[sessionId] != alias else { return }
        book.bySession[sessionId] = alias
        save()
    }

    /// `resolve` against the agent's default.
    static func resolved(_ override: String?, on agent: BackendID) -> String? {
        resolve(override: override, fallback: fallback(for: agent))
    }
}
