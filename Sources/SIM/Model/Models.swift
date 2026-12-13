import Foundation
import Observation

/// A model family, by the CLI alias that always means its latest version.
struct AgentModel: Hashable, Identifiable {
    let alias: String
    let label: String
    var id: String { alias }

    static let all = [
        AgentModel(alias: "fable", label: "Fable"),
        AgentModel(alias: "opus", label: "Opus"),
        AgentModel(alias: "sonnet", label: "Sonnet"),
        AgentModel(alias: "haiku", label: "Haiku"),
    ]
}

/// The app-wide default model and each chat's override, by session id.
/// An empty default means the CLI's own default (no `--model`).
@MainActor
@Observable
final class ModelBook {
    static let shared = ModelBook()
    var fallback: String = UserDefaults.standard.string(forKey: Models.defaultKey) ?? ""
    var bySession: [String: String] = Models.load()
}

@MainActor
enum Models {
    static let defaultKey = "defaultModel"
    private static var book: ModelBook { ModelBook.shared }
    private static let url = Paths.appSupport.appendingPathComponent("models.json")

    fileprivate static func load() -> [String: String] {
        guard let d = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return m
    }

    private static func save() {
        if let d = try? JSONEncoder().encode(book.bySession) { try? d.write(to: url, options: .atomic) }
    }

    /// The alias to run: the chat's pick, else the default; nil for the CLI's default.
    nonisolated static func resolve(override: String?, fallback: String?) -> String? {
        for pick in [override, fallback] {
            if let pick, !pick.isEmpty { return pick }
        }
        return nil
    }

    nonisolated static func args(_ alias: String?) -> [String] {
        alias.map { ["--model", $0] } ?? []
    }

    nonisolated static func label(_ alias: String?) -> String {
        AgentModel.all.first { $0.alias == alias }?.label ?? alias ?? "Default"
    }

    /// "claude-opus-5-5" → "Opus 5.5". Unknown shapes come back as they are.
    nonisolated static func label(id: String) -> String {
        let base = id.split(separator: "[").first.map(String.init) ?? id   // e.g. a "[1m]" context suffix
        var parts = base.split(separator: "-").map(String.init)
        if parts.first == "claude" { parts.removeFirst() }
        if let date = parts.last, date.count == 8, Int(date) != nil { parts.removeLast() }   // a dated snapshot
        guard let family = parts.first, family.first?.isLetter == true else { return id }
        let version = parts.dropFirst().prefix { Int($0) != nil }
        let rest = parts.dropFirst(1 + version.count)
        return ([family.capitalized] + [version.joined(separator: ".")].filter { !$0.isEmpty }
                + rest.map { $0.capitalized }).joined(separator: " ")
    }

    static var fallback: String? { book.fallback.isEmpty ? nil : book.fallback }

    /// The last model id a saved chat recorded, read from the end of its file.
    nonisolated static func lastModel(in file: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let tail: UInt64 = 256 * 1024
        try? h.seek(toOffset: size > tail ? size - tail : 0)
        guard let d = try? h.readToEnd() else { return nil }
        let text = String(decoding: d, as: UTF8.self)
        let marker = #""model":"claude-"#
        guard let r = text.range(of: marker, options: .backwards) else { return nil }
        let start = text.index(r.upperBound, offsetBy: -"claude-".count)
        guard let end = text[start...].firstIndex(of: "\"") else { return nil }
        return String(text[start..<end])
    }

    /// Best guess at what the CLI runs with no `--model`: its settings file,
    /// else whatever the most recent chat used.
    nonisolated static func cliDefault(settings: URL, recent: URL?) -> String? {
        if let d = try? Data(contentsOf: settings),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let m = obj["model"] as? String, !m.isEmpty { return m }
        return recent.flatMap(lastModel(in:))
    }

    /// Every open chat without its own pick switches over.
    static func setDefault(_ alias: String) {
        guard alias != book.fallback else { return }
        book.fallback = alias
        UserDefaults.standard.set(alias, forKey: defaultKey)
        Chat.defaultModelChanged()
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

    static func resolved(for sessionId: String?) -> String? {
        resolve(override: override(for: sessionId), fallback: fallback)
    }
}
