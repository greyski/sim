import Foundation
import Testing
import SIMCore
@testable import SIM

extension Sandboxed {
    /// Usage limits as the agent CLI reports them, and how the Buddy List reads them.
    @Suite struct UsageLimitsTests {
        nonisolated(unsafe) static let info: [String: Any] = [
            "status": "allowed", "rateLimitType": "five_hour",
            "unifiedWindows": [
                "seven_day": ["utilization": 0.14, "resetsAt": 1_797_703_200, "status": "allowed"],
                "five_hour": ["utilization": 0.02, "resetsAt": 1_797_238_200, "status": "allowed"],
            ],
        ]

        @Test func readsEachWindowInOrder() throws {
            let l = try #require(ClaudeUsage.limits(info: Self.info))
            #expect(l.windows.map(\.kind) == ["five_hour", "seven_day"])
            #expect(l.windows.map(\.label) == ["5-hour", "Weekly"])
            #expect(l.windows.map(\.percent) == [2, 14])
            #expect(l.windows[0].resets == Date(timeIntervalSince1970: 1_797_238_200))
        }

        @Test func nothingToReadIsNil() {
            #expect(ClaudeUsage.limits(info: ["status": "allowed"]) == nil)
            #expect(ClaudeUsage.limits(info: ["unifiedWindows": [String: Any]()]) == nil)
        }

        @Test func aWindowPastItsResetStartsAgain() throws {
            let l = try #require(ClaudeUsage.limits(info: Self.info))
            let between = Date(timeIntervalSince1970: 1_797_238_201)
            #expect(l.current(at: between).map(\.percent) == [0, 14])
        }

        @Test func aReplyKeepsWindowsItDoesNotMention() {
            let reset = Date(timeIntervalSince1970: 2_000_000_000)
            let old = UsageLimits(windows: [.init(kind: "five_hour", used: 0.1, resets: reset, status: "allowed"),
                                            .init(kind: "seven_day_overage_included", used: 0.5, resets: reset, status: "allowed")])
            let new = UsageLimits(windows: [.init(kind: "five_hour", used: 0.3, resets: reset, status: "allowed")])
            let merged = old.merged(with: new)
            #expect(merged.windows.map(\.kind) == ["five_hour", "seven_day_overage_included"])
            #expect(merged.windows.map(\.percent) == [30, 50])
        }

        @Test func travelsToThePhone() throws {
            let l = try #require(ClaudeUsage.limits(info: Self.info))
            let data = try JSONEncoder().encode(Wire.Update.usage(l))
            guard case .usage(let back) = try JSONDecoder().decode(Wire.Update.self, from: data) else {
                Issue.record("decoded as another update")
                return
            }
            #expect(back == l)
        }

        @Test func aRejectedWindowIsBlocked() {
            let w = UsageLimits.Window(kind: "five_hour", used: 1, resets: .now, status: "rejected")
            #expect(w.blocked)
            #expect(w.percent == 100)
        }

        @Test func theBarShowsTheFiveHourWindowAndFillsAtAnyLimit() throws {
            let reset = Date(timeIntervalSince1970: 2_000_000_000), before = reset.addingTimeInterval(-60)
            let open = UsageLimits(windows: [.init(kind: "five_hour", used: 0.3, resets: reset, status: "allowed"),
                                             .init(kind: "seven_day", used: 0.8, resets: reset, status: "allowed")])
            #expect(open.fraction(at: before) == 0.3)
            let weeklyHit = UsageLimits(windows: [.init(kind: "five_hour", used: 0.1, resets: reset, status: "allowed"),
                                                  .init(kind: "seven_day", used: 1, resets: reset, status: "rejected")])
            #expect(weeklyHit.fraction(at: before) == 1)
            #expect(weeklyHit.fraction(at: reset.addingTimeInterval(1)) == 0)
        }

        @Test func resetTimesReadShort() {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = .current
            let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9))!
            let later = now.addingTimeInterval(3 * 3600)
            #expect(UsageLimits.resetText(later, now: now, calendar: cal) == later.formatted(date: .omitted, time: .shortened))
            #expect(UsageLimits.resetText(now.addingTimeInterval(3 * 86400), now: now, calendar: cal).contains(" "))
            #expect(UsageLimits.resetText(now.addingTimeInterval(-1), now: now, calendar: cal) == "now")
        }
    }
}
