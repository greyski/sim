import Foundation
import SIMCore

/// The CLI's model aliases, ids and defaults.
enum ClaudeModels {
    /// Each family by the alias that always means its latest version.
    static let all = [
        AgentModel(alias: "fable", label: "Fable"),
        AgentModel(alias: "opus", label: "Opus"),
        AgentModel(alias: "sonnet", label: "Sonnet"),
        AgentModel(alias: "haiku", label: "Haiku"),
    ]

    static func args(_ alias: String?) -> [String] {
        alias.map { ["--model", $0] } ?? []
    }

    /// "claude-opus-5-5" → "Opus 5.5"; an alias gets its menu label. Unknown shapes come back as they are.
    static func label(id: String) -> String {
        if let m = all.first(where: { $0.alias == id }) { return m.label }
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

    /// The last model id a saved chat recorded, read from the end of its file.
    static func lastModel(in file: URL) -> String? {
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
    static func cliDefault(settings: URL, recent: URL?) -> String? {
        if let d = try? Data(contentsOf: settings),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let m = obj["model"] as? String, !m.isEmpty { return m }
        return recent.flatMap(lastModel(in:))
    }
}
