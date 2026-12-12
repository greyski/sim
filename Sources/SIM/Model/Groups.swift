import Foundation

/// The Buddy List's groups and each chat's group, saved as `groups.json`.
struct GroupStore: Codable {
    static let fallback = "Buddies"

    /// In display order.
    var groups: [String] = [GroupStore.fallback]
    /// Session id to group name.
    var assign: [String: String] = [:]
    /// Left over from when SIM also sorted chats automatically.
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

    /// `fallback` if unassigned or the group is gone.
    func group(of id: String) -> String {
        if let g = assign[id], groups.contains(g) { return g }
        return GroupStore.fallback
    }

    mutating func ensure(_ name: String) {
        if !groups.contains(name) { groups.append(name) }
    }
}
