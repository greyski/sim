import Foundation

/// The Buddy List's named groups and which group each chat belongs to,
/// persisted as `groups.json` in Application Support/SIM.
///
/// `groups` is the display order. Chats are assigned automatically by
/// `GroupSorter` unless listed in `manual`, which marks chats the user moved
/// by hand; those are never re-sorted. A chat whose assignment is missing or
/// points at a deleted group falls back to `fallback`.
struct GroupStore: Codable {
    static let fallback = "Buddies"

    var groups: [String] = [GroupStore.fallback]
    /// Session id to group name.
    var assign: [String: String] = [:]
    /// Session ids placed by the user; excluded from automatic sorting.
    var manual: Set<String> = []

    private static let url = Paths.appSupport.appendingPathComponent("groups.json")

    static func load() -> GroupStore {
        guard let d = try? Data(contentsOf: url),
              let s = try? JSONDecoder().decode(GroupStore.self, from: d) else { return GroupStore() }
        return s
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(self) { try? d.write(to: GroupStore.url, options: .atomic) }
    }

    /// The chat's group, or `fallback` if unassigned or the group is gone.
    func group(of id: String) -> String {
        if let g = assign[id], groups.contains(g) { return g }
        return GroupStore.fallback
    }

    /// Appends the group if it doesn't exist yet.
    mutating func ensure(_ name: String) {
        if !groups.contains(name) { groups.append(name) }
    }
}

/// Classifies chats into buddy groups with a one-shot model call.
///
/// Sends each chat's title and working folder, preferring existing group
/// names. Returns session id to group name; malformed or failed replies yield
/// an empty or partial map, never an error.
enum GroupSorter {
    static func sort(_ buddies: [Buddy], existing: [String]) async -> [String: String] {
        guard !buddies.isEmpty else { return [:] }
        let listing = buddies.enumerated().map { i, b in
            let folder = b.cwd.map { ($0 as NSString).lastPathComponent } ?? ""
            return "\(i + 1)\t\(b.title)\t\(folder)"
        }.joined(separator: "\n")
        let system = """
        You sort chat sessions into groups for a buddy list, like the classic Buddies / Family / \
        Co-Workers. Each line is: number, chat title, working folder. Group by theme or \
        project (for example "Travel", "Cooking", "Home", "Money", "Writing"). Prefer the \
        existing groups when one fits; otherwise make a new group. Keep the total to at most \
        8 groups. Names are 1 or 2 words, Title Case. Reply with only a JSON object mapping \
        each number (as a string) to its group name.
        """
        let input = "Existing groups: \(existing.joined(separator: ", "))\n\nChats:\n\(listing)"
        guard let reply = await OneShot.ask(system: system, input: input),
              let open = reply.firstIndex(of: "{"), let close = reply.lastIndex(of: "}"),
              let data = String(reply[open...close]).data(using: .utf8),
              let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in map {
            guard let i = Int(k), i >= 1, i <= buddies.count, let g = v as? String else { continue }
            let name = g.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && name.count <= 30 { out[buddies[i - 1].id] = name }
        }
        return out
    }
}
