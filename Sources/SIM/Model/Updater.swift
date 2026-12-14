import AppKit
import Foundation

/// Checks GitHub for a newer release and installs it: download, verify,
/// quit, swap the app bundle, reopen. Only offered for an installed copy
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
    @ObservationIgnored private var downloadURL: URL?
    /// Set once the new app is unpacked; the swap runs as SIM quits.
    @ObservationIgnored private var pending: URL?
    @ObservationIgnored private var timer: Timer?

    nonisolated static let releaseAPI = URL(string: "https://api.github.com/repos/greyski/sim/releases/latest")!

    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    var isInstalledCopy: Bool { Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent == "Applications" }

    /// How often to look for a release, at most.
    static let interval: TimeInterval = 3600
    @ObservationIgnored private var lastCheck: Date?
    @ObservationIgnored private var activation: NSObjectProtocol?

    /// Checks now, then hourly and whenever SIM comes forward (at most once an hour).
    func start() {
        guard Paths.sandbox == nil, timer == nil else { return }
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
        return version
    }

    func dismiss() {
        dismissed = available
        available = nil
    }

    /// Downloads and checks the new version, then quits so it can be swapped in.
    func update() {
        guard let downloadURL, let version = available, isInstalledCopy, !working else { return }
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                let app = try await Self.download(downloadURL, expecting: version)
                pending = app
                NSApp.terminate(nil)
                pending = nil   // reached only if the quit was cancelled
            } catch {
                problem = "Couldn't update: \(error.localizedDescription)"
            }
        }
    }

    /// Call from `applicationWillTerminate`: hands the swap to a shell that
    /// waits for SIM to exit, replaces the bundle and reopens it.
    func installIfPending() {
        guard let app = pending else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", Self.swapScript(pid: ProcessInfo.processInfo.processIdentifier,
                                             app: app, dest: Bundle.main.bundleURL, reopen: true)]
        try? p.run()
        Log.info("update: installing over \(Bundle.main.bundleURL.path)")
    }

    /// Waits for `pid` to exit, then moves `app` to `dest`, keeping the old
    /// copy until the new one is in place so a failure never leaves no app.
    nonisolated static func swapScript(pid: Int32, app: URL, dest: URL, reopen: Bool) -> String {
        let q = { AgentCLI.quote([$0]) }
        let old = dest.path + ".old"
        return """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf \(q(old))
        if mv \(q(dest.path)) \(q(old)); then
          if mv \(q(app.path)) \(q(dest.path)); then rm -rf \(q(old)); else mv \(q(old)) \(q(dest.path)); fi
        fi
        xattr -dr com.apple.quarantine \(q(dest.path)) 2>/dev/null
        \(reopen ? "open " + q(dest.path) : "true")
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
