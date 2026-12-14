import Foundation
import Testing
@testable import SIM

extension Sandboxed {
    /// Version comparison and the bundle swap behind in-app updates.
    @Suite struct UpdaterTests {
        @Test(arguments: [
            ("0.3.2", "0.3.1", true),
            ("0.10.0", "0.9.9", true),
            ("1.0", "0.99.1", true),
            ("0.3.1", "0.3.1", false),
            ("0.3.0", "0.3.1", false),
        ])
        func comparesVersionsNumerically(_ version: String, _ current: String, _ newer: Bool) {
            #expect(Updater.isNewer(version, than: current) == newer)
        }

        private static func fixture() throws -> (dir: URL, dest: URL, app: URL) {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("swap-\(UUID().uuidString)")
            let dest = dir.appendingPathComponent("Applications/SIM.app"), app = dir.appendingPathComponent("new/SIM.app")
            for (url, text) in [(dest, "old"), (app, "new")] {
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
                try text.write(to: url.appendingPathComponent("v"), atomically: true, encoding: .utf8)
            }
            return (dir, dest, app)
        }

        private static func version(_ app: URL) throws -> String {
            try String(contentsOf: app.appendingPathComponent("v"), encoding: .utf8)
        }

        @Test func swapReplacesTheAppAndReopenClearsTheOldCopy() throws {
            let fm = FileManager.default
            let f = try Self.fixture()
            defer { try? fm.removeItem(at: f.dir) }
            let old = try Updater.swap(f.app, into: f.dest)
            #expect(try Self.version(f.dest) == "new")
            #expect(try Self.version(old) == "old")
            #expect(!fm.fileExists(atPath: f.app.path))

            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", Updater.reopenScript(pid: 999_999, dest: f.dest, old: old)
                .replacingOccurrences(of: "\nopen -n", with: "\ntrue")]
            try p.run()
            p.waitUntilExit()
            #expect(try Self.version(f.dest) == "new")
            #expect(!fm.fileExists(atPath: old.path))
        }

        @Test func failedSwapKeepsTheOldApp() throws {
            let fm = FileManager.default
            let f = try Self.fixture()
            defer { try? fm.removeItem(at: f.dir) }
            #expect(throws: (any Error).self) {
                try Updater.swap(f.dir.appendingPathComponent("missing/SIM.app"), into: f.dest)
            }
            #expect(try Self.version(f.dest) == "old")
        }
    }
}
