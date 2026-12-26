import Foundation

/// How much of an agent account's usage allowance is spent, per window, as its
/// CLI reports it. Windows come shortest first; past their reset time they count as fresh.
public struct UsageLimits: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable, Identifiable {
        /// The agent's own id for the window, stable across reports.
        public let kind: String
        /// What the person sees, like "Weekly"; nil from older Macs.
        public let name: String?
        /// 0 to 1.
        public let used: Double
        public let resets: Date
        /// "allowed", "allowed_warning" or "rejected" (at the limit).
        public let status: String

        public var id: String { kind }

        public init(kind: String, name: String? = nil, used: Double, resets: Date, status: String) {
            self.kind = kind; self.name = name; self.used = used; self.resets = resets; self.status = status
        }

        public var label: String {
            if let name { return name }
            // Older Macs sent only the kind.
            return switch kind {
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

    /// `newer` with any window it doesn't mention kept from here, since a reply
    /// may report only the windows that apply to its model. Order stays as first reported.
    public func merged(with newer: UsageLimits) -> UsageLimits {
        let fresh = Dictionary(newer.windows.map { ($0.kind, $0) }) { a, _ in a }
        let known = Set(windows.map(\.kind))
        return UsageLimits(windows: windows.map { fresh[$0.kind] ?? $0 } + newer.windows.filter { !known.contains($0.kind) })
    }

    /// The windows as of `now`: one whose reset time has passed starts again at zero.
    public func current(at now: Date = .now) -> [Window] {
        windows.map { w in
            w.resets > now ? w : Window(kind: w.kind, used: 0, resets: w.resets, status: "allowed")
        }
    }

    /// How full the usage bar is: the shortest window's share used, or all of it
    /// while any window has reached its limit.
    public func fraction(at now: Date = .now) -> Double {
        let windows = current(at: now)
        if windows.contains(where: \.blocked) { return 1 }
        return min(max(windows.first?.used ?? 0, 0), 1)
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
