import Foundation

/// The Buddy List's groups and each chat's group, saved as `groups.json`.
struct GroupStore: Codable {
    static let fallback = "Buddies"

    /// In display order.
    var groups: [String] = [GroupStore.fallback]
    /// Session id to group name.
    var assign: [String: String] = [:]

    private static let file = "groups.json"

    static func load() -> GroupStore { JSONFile.load(file) ?? GroupStore() }
    func save() { JSONFile.save(self, to: GroupStore.file, pretty: true) }

    /// `fallback` if unassigned or the group is gone.
    func group(of id: String) -> String {
        if let g = assign[id], groups.contains(g) { return g }
        return GroupStore.fallback
    }

    mutating func ensure(_ name: String) {
        if !groups.contains(name) { groups.append(name) }
    }
}
