import Foundation
import SIMCore

enum ClaudeUsage {
    private static let names = ["five_hour": "5-hour", "seven_day": "Weekly", "seven_day_overage_included": "Weekly extra"]
    private static let order = ["five_hour", "seven_day"]

    /// Reads a `rate_limit_event`'s `rate_limit_info`, shortest window first. Nil when it has no windows.
    static func limits(info: [String: Any]) -> UsageLimits? {
        guard let unified = info["unifiedWindows"] as? [String: Any] else { return nil }
        let windows: [UsageLimits.Window] = unified.compactMap { kind, value in
            guard let w = value as? [String: Any],
                  let used = (w["utilization"] as? NSNumber)?.doubleValue,
                  let resets = (w["resetsAt"] as? NSNumber)?.doubleValue else { return nil }
            return .init(kind: kind, name: names[kind], used: used, resets: Date(timeIntervalSince1970: resets),
                         status: w["status"] as? String ?? "allowed")
        }
        .sorted { (order.firstIndex(of: $0.kind) ?? order.count, $0.kind) < (order.firstIndex(of: $1.kind) ?? order.count, $1.kind) }
        return windows.isEmpty ? nil : UsageLimits(windows: windows)
    }
}
