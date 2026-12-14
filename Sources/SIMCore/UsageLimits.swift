import Foundation

/// How much of the account's usage allowance is spent, per window, as the agent
/// CLI reports it with each reply. Windows past their reset time count as fresh.
public struct UsageLimits: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable, Identifiable {
        /// "five_hour" or "seven_day" as reported; others are kept as they come.
        public let kind: String
        /// 0 to 1.
        public let used: Double
        public let resets: Date
        /// "allowed", "allowed_warning" or "rejected".
        public let status: String

        public var id: String { kind }

        public init(kind: String, used: Double, resets: Date, status: String) {
            self.kind = kind; self.used = used; self.resets = resets; self.status = status
        }

        public var label: String {
            switch kind {
            case "five_hour": "5-hour"
            case "seven_day": "Weekly"
            case "seven_day_overage_included": "Weekly extra"
            default: kind.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }

        /// Whole percent, 0 to 100.
        public var percent: Int { Int((min(max(used, 0), 1) * 100).rounded()) }

        public var blocked: Bool { status == "rejected" }
    }

    public let windows: [Window]

    public init(windows: [Window]) { self.windows = windows }

    /// Reads a `rate_limit_event`'s `rate_limit_info`. Nil when it has no windows.
    public init?(info: [String: Any]) {
        guard let unified = info["unifiedWindows"] as? [String: Any] else { return nil }
        let order = ["five_hour", "seven_day"]
        let windows: [Window] = unified.compactMap { kind, value in
            guard let w = value as? [String: Any],
                  let used = (w["utilization"] as? NSNumber)?.doubleValue,
                  let resets = (w["resetsAt"] as? NSNumber)?.doubleValue else { return nil }
            return Window(kind: kind, used: used, resets: Date(timeIntervalSince1970: resets),
                          status: w["status"] as? String ?? "allowed")
        }
        .sorted { (order.firstIndex(of: $0.kind) ?? order.count, $0.kind) < (order.firstIndex(of: $1.kind) ?? order.count, $1.kind) }
        guard !windows.isEmpty else { return nil }
        self.windows = windows
    }

    /// `newer` with any window it doesn't mention kept from here, since a reply
    /// only reports the windows that apply to its model.
    public func merged(with newer: UsageLimits) -> UsageLimits {
        let kinds = Set(newer.windows.map(\.kind))
        let order = ["five_hour", "seven_day"]
        return UsageLimits(windows: (newer.windows + windows.filter { !kinds.contains($0.kind) })
            .sorted { (order.firstIndex(of: $0.kind) ?? order.count, $0.kind) < (order.firstIndex(of: $1.kind) ?? order.count, $1.kind) })
    }

    /// The windows as of `now`: one whose reset time has passed starts again at zero.
    public func current(at now: Date = .now) -> [Window] {
        windows.map { w in
            w.resets > now ? w : Window(kind: w.kind, used: 0, resets: w.resets, status: "allowed")
        }
    }

    /// How full the usage bar is: the 5-hour window's share used, or all of it
    /// while any window has reached its limit.
    public func fraction(at now: Date = .now) -> Double {
        let windows = current(at: now)
        if windows.contains(where: \.blocked) { return 1 }
        let short = windows.first { $0.kind == "five_hour" } ?? windows.first
        return min(max(short?.used ?? 0, 0), 1)
    }

    /// When the window resets, short: "7:30 PM" today, otherwise "Fri 2 PM".
    public static func resetText(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if date <= now { return "now" }
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if date.timeIntervalSince(now) < 6 * 24 * 3600 {
            return date.formatted(.dateTime.weekday(.abbreviated)) + " " + time
        }
        return date.formatted(.dateTime.month(.abbreviated).day()) + " " + time
    }
}
