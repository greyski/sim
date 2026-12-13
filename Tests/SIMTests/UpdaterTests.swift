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

        @Test func swapReplacesTheApp() throws {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("swap-\(UUID().uuidString)")
            let dest = dir.appendingPathComponent("Applications/SIM.app"), app = dir.appendingPathComponent("new/SIM.app")
            defer { try? fm.removeItem(at: dir) }
            for (url, text) in [(dest, "old"), (app, "new")] {
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
                try text.write(to: url.appendingPathComponent("v"), atomically: true, encoding: .utf8)
            }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", Updater.swapScript(pid: 999_999, app: app, dest: dest, reopen: false)]
            try p.run()
            p.waitUntilExit()
            #expect(try String(contentsOf: dest.appendingPathComponent("v"), encoding: .utf8) == "new")
            #expect(!fm.fileExists(atPath: dest.path + ".old"))
            #expect(!fm.fileExists(atPath: app.path))
        }
    }
}
