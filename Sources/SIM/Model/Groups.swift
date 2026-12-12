import Foundation

/// The Buddy List's named groups and which group each chat belongs to,
/// persisted as `groups.json` in Application Support/SIM.
///
/// `groups` is the display order. Chats are only grouped by hand; a new
/// chat, or one whose group was deleted, shows in `fallback`. `manual` lists
/// chats the user placed (kept from when SIM also sorted automatically).
struct GroupStore: Codable {
    static let fallback = "Buddies"

    var groups: [String] = [GroupStore.fallback]
    /// Session id to group name.
    var assign: [String: String] = [:]
    /// Session ids placed by the user.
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
