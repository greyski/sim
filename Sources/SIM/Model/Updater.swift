import AppKit
import Foundation

/// Checks GitHub for a newer release and installs it: download, verify,
/// swap the app bundle, quit, reopen. Only offered for an installed copy
/// (in an Applications folder), never for a development build.
@MainActor
@Observable
final class Updater {
    static let shared = Updater()

    /// A newer version waiting to be installed, e.g. "0.3.2".
    private(set) var available: String?
    private(set) var notesURL: URL?
    private(set) var working = false
    var problem: String?
    @ObservationIgnored private var dismissed: String?
    @ObservationIgnored private var announced: String?
    @ObservationIgnored private var downloadURL: URL?
    /// Where the old copy was set aside once the new one is in place.
    @ObservationIgnored private var replaced: URL?
    @ObservationIgnored private var timer: Timer?

    nonisolated static let releaseAPI = URL(string: "https://api.github.com/repos/greyski/sim/releases/latest")!

    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    var isInstalledCopy: Bool { Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent == "Applications" }

    /// How often to look for a release, at most.
    static let interval: TimeInterval = 3600
    @ObservationIgnored private var lastCheck: Date?
    @ObservationIgnored private var activation: NSObjectProtocol?

    /// Preference holding the version an update started from, until the new copy reports in.
    nonisolated static let updatingFromKey = "updatingFrom"

    /// Reports, on the first launch after an update, whether the new version is the one running.
    private func reportFinishedUpdate() {
        guard let from = Paths.defaults.string(forKey: Self.updatingFromKey) else { return }
        Paths.defaults.removeObject(forKey: Self.updatingFromKey)
        Events.record(Self.isNewer(current, than: from) ? "update.finished" : "update.failed",
                      ["from": from, "step": "reopen", "reason": Self.isNewer(current, than: from) ? "" : "still on the old version"])
    }

    /// Launch argument that installs an available update right away, without asking.
    static let installArgument = "--update"

    /// Checks now, then hourly and whenever SIM comes forward (at most once an hour).
    func start() {
        if ProcessInfo.processInfo.arguments.contains(Self.installArgument) {
            Task {
                if await check() != nil { update() }
                if let problem { Log.info("update: \(problem)") }
            }
            return
        }
        guard Paths.sandbox == nil, timer == nil else { return }
        reportFinishedUpdate()
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { _ in
            Task { @MainActor in Updater.shared.checkIfDue() }
        }
        activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                            object: nil, queue: .main) { _ in
            Task { @MainActor in Updater.shared.checkIfDue() }
        }
    }

    private func checkIfDue() {
        if let lastCheck, Date().timeIntervalSince(lastCheck) < Self.interval - 60 { return }
        lastCheck = Date()
        Task { await check() }
    }

    /// Returns the newer version found, if any.
    @discardableResult
    func check() async -> String? {
        var req = URLRequest(url: Self.releaseAPI)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("SIM", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let assets = obj["assets"] as? [[String: Any]] ?? []
        guard Self.isNewer(version, than: current),
              let zip = assets.first(where: { $0["name"] as? String == "SIM.zip" })?["browser_download_url"] as? String
        else { return nil }
        downloadURL = URL(string: zip)
        notesURL = (obj["html_url"] as? String).flatMap(URL.init(string:))
        if dismissed != version { available = version }
        Log.info("update: \(version) available (have \(current))")
        if announced != version {
            announced = version
            Events.record("update.available", ["to": version, "installed": String(isInstalledCopy)])
        }
        return version
    }

    func dismiss() {
        dismissed = available
        available = nil
    }

    /// Downloads and checks the new version, puts it in place of this copy,
    /// then quits; SIM reopens as the new version. Every failure shows in `problem`.
    func update() {
        guard !working else { return }
        guard let downloadURL, let version = available else {
            problem = "Couldn't update: the new version wasn't found. Choose Check for Updates and try again."
            Events.record("update.failed", ["step": "start", "reason": "no version or download"])
            return
        }
        guard isInstalledCopy else {
            problem = "Couldn't update: this copy isn't in an Applications folder. Use the install line instead."
            Events.record("update.failed", ["step": "start", "reason": "not in Applications", "to": version])
            return
        }
        Events.record("update.start", ["to": version])
        working = true
        problem = nil
        Log.info("update: downloading \(version)")
        Task {
            defer { working = false }
            do {
                var step = "download"
                let app: URL
                do {
                    app = try await Self.download(downloadURL, expecting: version)
                    step = "swap"
                    replaced = try Self.swap(app, into: Bundle.main.bundleURL)
                } catch {
                    Events.record("update.failed", ["step": step, "to": version, "reason": "\(error)"])
                    throw error
                }
                Log.info("update: \(version) is in place at \(Bundle.main.bundleURL.path)")
                Events.record("update.swapped", ["to": version])
                Paths.defaults.set(current, forKey: Self.updatingFromKey)
                NSApp.terminate(nil)
                problem = "SIM \(version) is installed. Quit SIM to start using it."   // the quit was cancelled
                Events.record("update.quit_cancelled", ["to": version])
            } catch {
                Log.info("update: failed: \(error)")
                problem = "Couldn't update: \(error.localizedDescription)"
            }
        }
    }

    /// Call from `applicationWillTerminate`: after an update, a shell waits
    /// for SIM to exit, clears the old copy and opens the new one.
    func reopenIfUpdated() {
        guard let old = replaced else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", Self.reopenScript(pid: ProcessInfo.processInfo.processIdentifier,
                                               dest: Bundle.main.bundleURL, old: old)]
        do {
            try p.run()
        } catch {
            Log.info("update: couldn't reopen: \(error)")
            Events.record("update.failed", ["step": "reopen", "reason": "\(error)"])
        }
        Log.info("update: reopening \(Bundle.main.bundleURL.path)")
    }

    /// Moves `app` to `dest`, setting the copy at `dest` aside first so a
    /// failure never leaves no app. Returns where the old copy went.
    @discardableResult
    nonisolated static func swap(_ app: URL, into dest: URL) throws -> URL {
        let fm = FileManager.default
        let old = dest.deletingLastPathComponent().appendingPathComponent(dest.lastPathComponent + ".old")
        try? fm.removeItem(at: old)
        try fm.moveItem(at: dest, to: old)
        do {
            try fm.moveItem(at: app, to: dest)
        } catch {
            try? fm.moveItem(at: old, to: dest)
            throw error
        }
        return old
    }

    /// Waits for `pid` to exit, removes the `old` copy and opens `dest`.
    nonisolated static func reopenScript(pid: Int32, dest: URL, old: URL) -> String {
        let q = { AgentCLI.quote([$0]) }
        return """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf \(q(old.path))
        xattr -dr com.apple.quarantine \(q(dest.path)) 2>/dev/null
        open -n \(q(dest.path))
        """
    }

    /// The unpacked SIM.app, after checking it's SIM at the expected version.
    nonisolated static func download(_ url: URL, expecting version: String,
                                     bundleID: String? = Bundle.main.bundleIdentifier) async throws -> URL {
        let (file, _) = try await URLSession.shared.download(from: url)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SIM-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", file.path, dir.path]
        try unzip.run()
        unzip.waitUntilExit()
        let app = dir.appendingPathComponent("SIM.app")
        guard unzip.terminationStatus == 0, let bundle = Bundle(url: app),
              bundle.bundleIdentifier == bundleID,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version
        else { throw UpdateError.badDownload }
        return app
    }

    enum UpdateError: LocalizedError {
        case badDownload
        var errorDescription: String? { "the download wasn't the expected version of SIM." }
    }

    /// Compares dotted versions numerically: 0.10.0 is newer than 0.9.1.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
