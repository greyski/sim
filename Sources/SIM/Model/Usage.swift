import Foundation
import Observation
import SIMCore

/// Each agent's latest usage limits, as its chats hear about them, kept across launches.
@MainActor
@Observable
final class Usage {
    static let shared = Usage()
    nonisolated static let key = "usageLimits.byAgent"

    private(set) var limits: [BackendID: UsageLimits] = [:]

    private init() {
        if let d = Paths.defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: UsageLimits].self, from: d) {
            for (k, v) in saved { limits[BackendID(rawValue: k)] = v }
        } else if let d = Paths.defaults.data(forKey: "usageLimits"),
                  let old = try? JSONDecoder().decode(UsageLimits.self, from: d) {
            // Before limits were per agent there was one set, and it was Claude's.
            limits[.claude] = old
        }
    }

    /// The agents with limits, in `Backends` order.
    var byAgent: [(agent: any AgentBackend, limits: UsageLimits)] {
        Backends.all.compactMap { a in limits[a.id].map { (a, $0) } }
    }

    func update(_ reported: UsageLimits, for agent: BackendID) {
        let old = limits[agent]
        let new = old.map { $0.merged(with: reported) } ?? reported
        guard new != old else { return }
        let wasBlocked = old?.windows.contains(where: \.blocked) ?? false
        limits[agent] = new
        let saved = Dictionary(uniqueKeysWithValues: limits.map { ($0.key.rawValue, $0.value) })
        if let d = try? JSONEncoder().encode(saved) { Paths.defaults.set(d, forKey: Self.key) }
        PhoneBridge.shared.sendUsage(new, for: agent)
        let blocked = new.windows.filter(\.blocked)
        if !blocked.isEmpty, !wasBlocked {
            Events.record("limits.reached", ["agent": agent.rawValue, "windows": blocked.map(\.kind).joined(separator: ",")])
        }
    }
}
