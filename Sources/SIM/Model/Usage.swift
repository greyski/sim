import Foundation
import Observation
import SIMCore

/// The latest usage limits any chat heard about, kept across launches.
@MainActor
@Observable
final class Usage {
    static let shared = Usage()
    nonisolated static let key = "usageLimits"

    private(set) var limits: UsageLimits?

    private init() {
        limits = Paths.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(UsageLimits.self, from: $0) }
    }

    func update(_ reported: UsageLimits) {
        let new = limits.map { $0.merged(with: reported) } ?? reported
        guard new != limits else { return }
        let wasBlocked = limits?.windows.contains(where: \.blocked) ?? false
        limits = new
        if let d = try? JSONEncoder().encode(new) { Paths.defaults.set(d, forKey: Self.key) }
        PhoneBridge.shared.sendUsage(new)
        let blocked = new.windows.filter(\.blocked)
        if !blocked.isEmpty, !wasBlocked {
            Events.record("limits.reached", ["windows": blocked.map(\.kind).joined(separator: ",")])
        }
    }
}
