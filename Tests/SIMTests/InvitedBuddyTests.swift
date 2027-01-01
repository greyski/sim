import Foundation
import Testing
import SIMCore
@testable import SIM

extension Sandboxed {
    @Suite @MainActor struct InvitedBuddyTests {
        /// A buddy folder whose run writes `result` (JSON) and exits with `exit`.
        func source(_ name: String, result: String?, exit: Int = 0, schedule: String = #"{"hours": [1, 0], "minute": 30}"#) throws -> URL {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("buddy-\(UUID().uuidString)/\(name)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let manifest = #"{"name": "\#(name)", "screenName": "TestBuddy", "icon": "camera", "summary": "Tests things.", "run": ["./go.sh"], "schedule": \#(schedule)}"#
            try manifest.write(to: dir.appendingPathComponent("buddy.json"), atomically: true, encoding: .utf8)
            let write = result.map { "print -r -- '\($0)' > \"$BUDDY_RESULT\"" } ?? "echo 'camera list never loaded'"
            let script = "#!/bin/zsh\n[ -d \"$BUDDY_STATE\" ] || exit 9\n\(write)\nexit \(exit)\n"
            let go = dir.appendingPathComponent("go.sh")
            try script.write(to: go, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: go.path)
            return dir
        }

        func run(_ name: String, _ reason: String) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/zsh")
            p.arguments = [InvitedBuddies.folder(name).appendingPathComponent("run").path, reason]
            try p.run()
            p.waitUntilExit()
        }

        @Test func manifestRulesAreEnforced() throws {
            let good = try #require(BuddyManifest.load(from: try source("good-one", result: nil)))
            #expect(good.screenName == "TestBuddy")
            var bad = good
            for change in [{ (m: inout BuddyManifest) in m.name = "Has Spaces" },
                           { $0.screenName = "no spaces allowed" },
                           { $0.run = [] },
                           { $0.schedule.hours = [24] }] {
                bad = good
                change(&bad)
                #expect(!bad.valid)
            }
        }

        @Test func aRunIsCollectedOnceAndScheduledOnesReportInTheChat() throws {
            let name = "runner-\(UUID().uuidString.prefix(8).lowercased())"
            let m = try #require(BuddyManifest.load(from: try source(name, result: #"{"message": "3 clips saved", "alert": "3 saved"}"#)))
            try InvitedBuddies.install(m, from: try source(name, result: #"{"message": "3 clips saved", "alert": "3 saved"}"#))
            try run(name, "scheduled")
            try run(name, "manual")

            let runs = InvitedBuddies.collect(name)
            #expect(runs.map(\.reason).sorted() == ["manual", "scheduled"])
            #expect(runs.allSatisfy { $0.exit == 0 && $0.result.message == "3 clips saved" })
            #expect(InvitedBuddies.collect(name).isEmpty)
            #expect(InvitedBuddies.runs(name).count == 2)

            JSONFile.save([name: "sid-\(name)"], to: "invited.json")
            let lines = InvitedBuddies.reports(for: "sid-\(name)")
            #expect(lines.map(\.text) == ["3 clips saved"])
            #expect(InvitedBuddies.reports(for: "someone-else").isEmpty)
        }

        @Test func aFailedRunWithNoResultReportsItsLastOutputLine() throws {
            let name = "fails-\(UUID().uuidString.prefix(8).lowercased())"
            let src = try source(name, result: nil, exit: 3)
            try InvitedBuddies.install(try #require(BuddyManifest.load(from: src)), from: src)
            try run(name, "scheduled")
            let r = try #require(InvitedBuddies.collect(name).first)
            #expect(r.exit == 3)
            #expect(r.line == "This run failed (exit 3): camera list never loaded")
            #expect(r.result.alert != nil)
        }

        @Test func settingsReplaceTheScheduleOnlyWhenValid() throws {
            let name = "sched-\(UUID().uuidString.prefix(8).lowercased())"
            let src = try source(name, result: nil)
            let m = try #require(BuddyManifest.load(from: src))
            try InvitedBuddies.install(m, from: src)
            let settings = InvitedBuddies.folder(name).appendingPathComponent("settings.json")
            #expect(InvitedBuddies.currentSchedule(name, manifest: m) == m.schedule)

            try #"{"cameras": ["a"], "schedule": {"hours": [2, 5], "minute": 55}}"#.write(to: settings, atomically: true, encoding: .utf8)
            let s = InvitedBuddies.currentSchedule(name, manifest: m)
            #expect(s == BuddySchedule(hours: [2, 5], minute: 55))
            let times = InvitedBuddies.job(name, schedule: s)["StartCalendarInterval"] as? [[String: Int]]
            #expect(times == [["Hour": 2, "Minute": 55], ["Hour": 5, "Minute": 55]])

            try #"{"schedule": {"hours": [], "minute": 0}}"#.write(to: settings, atomically: true, encoding: .utf8)
            #expect(InvitedBuddies.currentSchedule(name, manifest: m) == m.schedule)
        }

        @Test func reportsSitAmongDatedLinesInTimeOrder() {
            let t = Date(timeIntervalSince1970: 1_000)
            let lines = [ChatLine(kind: .me, text: "hi", at: t), ChatLine(kind: .step, text: "Ran a command"),
                         ChatLine(kind: .agent, text: "later", at: t + 100)]
            let merged = ChatLine.merge([ChatLine(kind: .agent, text: "early", at: t - 5),
                                         ChatLine(kind: .agent, text: "middle", at: t + 50),
                                         ChatLine(kind: .agent, text: "last", at: t + 500)], into: lines)
            #expect(merged.map(\.text) == ["early", "hi", "Ran a command", "middle", "later", "last"])
        }

        @Test func anAlertCarriesTheBuddysOwnMessage() {
            #expect(PushNote(chat: "c", name: "TestBuddy", message: "3 saved").body == "3 saved")
            #expect(PushNote(chat: "c", name: "TestBuddy", question: "Sign in?", message: "x").body == "Asks: Sign in?")
            #expect(PushNote(chat: "c", name: "TestBuddy").body == "TestBuddy is done.")
        }
    }
}
