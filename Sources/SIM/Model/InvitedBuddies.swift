import AppKit
import Foundation
import Observation

/// What an invited buddy's folder declares in `buddy.json`. The folder also holds
/// `SKILL.md`, the instructions its agent follows to set it up and answer questions.
struct BuddyManifest: Codable, Equatable {
    /// Lowercase letters, numbers and dashes; names its installed folder.
    var name: String
    var screenName: String
    /// A buddy icon id.
    var icon: String
    /// A `Tint` name.
    var tint: String?
    var summary: String
    /// What it touches, in plain words.
    var needs: [String]?
    /// The command a run starts, relative to the buddy's folder.
    var run: [String]
    /// When it runs until setup changes it.
    var schedule: BuddySchedule

    static let file = "buddy.json"

    /// Nil when a field is missing or doesn't fit its rules.
    static func load(from folder: URL) -> BuddyManifest? {
        guard let d = try? Data(contentsOf: folder.appendingPathComponent(file)),
              let m = try? JSONDecoder().decode(BuddyManifest.self, from: d),
              m.valid else { return nil }
        return m
    }

    var valid: Bool {
        !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
            && ScreenNames.valid(screenName) == screenName && !run.isEmpty && schedule.valid
    }
}

/// Hours of the day, each at `minute`.
struct BuddySchedule: Codable, Equatable {
    var hours: [Int]
    var minute: Int

    var valid: Bool { !hours.isEmpty && hours.allSatisfy((0...23).contains) && (0...59).contains(minute) }
}

/// What a run leaves in `result.json` for SIM to report. All optional: a run with
/// nothing to say posts nothing.
struct BuddyRunResult: Codable, Equatable {
    /// Posted in the buddy's chat.
    var message: String?
    /// Sent as an alert to the Mac and the paired phone.
    var alert: String?
    /// Needs the person; posted in the chat and sent as a question alert.
    var question: String?
}

/// One finished run, as kept in `runs.jsonl`.
struct BuddyRun: Codable, Equatable {
    var id: String
    /// "scheduled", or "test" / "manual" for runs the agent starts.
    var reason: String
    var started: Date
    var ended: Date
    var exit: Int32
    var result: BuddyRunResult

    /// What the chat shows for it, if anything.
    var line: String? { result.question ?? result.message }
}

/// Buddies the person invited: installed copies that run on a schedule without
/// opening anything, and report each run in their own chat.
///
/// Each lives in `Buddies/<name>/` in app support: `code/` (the buddy's folder as
/// invited), `settings.json` (written during setup; a `schedule` key there
/// replaces the manifest's), `state/` (the buddy's own files), a `run` script,
/// `runs/<time>-<pid>/` per run (`output.log`, `result.json`, `reason`, `exit`) and
/// `runs.jsonl`, one line per finished run.
@MainActor
@Observable
final class InvitedBuddies {
    static let shared = InvitedBuddies()

    /// The chat each invited buddy talks in, by name; nil until its chat starts.
    private(set) var sessions: [String: String] = InvitedBuddies.loadSessions()
    @ObservationIgnored private var timer: Timer?

    nonisolated static var root: URL { Paths.appSupport.appendingPathComponent("Buddies", isDirectory: true) }
    nonisolated static func folder(_ name: String) -> URL { root.appendingPathComponent(name, isDirectory: true) }
    private nonisolated static let sessionsFile = "invited.json"

    nonisolated private static func loadSessions() -> [String: String] { JSONFile.load(sessionsFile) ?? [:] }

    /// The buddy talking in `sessionId`, if it's one.
    func name(for sessionId: String) -> String? { sessions.first { $0.value == sessionId }?.key }

    func manifest(_ name: String) -> BuddyManifest? {
        BuddyManifest.load(from: Self.folder(name).appendingPathComponent("code"))
    }

    /// Keeps every schedule current and reports finished runs, now and every 20 s.
    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            MainActor.assumeIsolated { InvitedBuddies.shared.refresh() }
        }
    }

    func refresh() {
        for name in installed() {
            schedule(name)
            for run in Self.collect(name) { report(run, from: name) }
        }
    }

    /// Installed buddy names.
    nonisolated static func installed() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.filter { FileManager.default.fileExists(atPath: folder($0).appendingPathComponent("code/\(BuddyManifest.file)").path) }
            .sorted()
    }
    private func installed() -> [String] { Self.installed() }

    // MARK: Invite

    enum InviteError: LocalizedError {
        case noManifest, noAgent
        var errorDescription: String? {
            switch self {
            case .noManifest: "That folder has no valid \(BuddyManifest.file)."
            case .noAgent: "Connect an agent in Agents first."
            }
        }
    }

    private static let lastFolderKey = "inviteFolder"

    /// Asks for a buddy's folder, then invites it.
    func pickAndInvite() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose a buddy's folder (it has a \(BuddyManifest.file))."
        panel.prompt = "Invite"
        // Where the last buddy came from, else where new chats start.
        panel.directoryURL = Paths.defaults.url(forKey: Self.lastFolderKey) ?? Chat.workingFolder(nil)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Paths.defaults.set(url.deletingLastPathComponent(), forKey: Self.lastFolderKey)
        do { try invite(from: url) } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't invite that buddy"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    /// Installs the buddy (again, keeping its settings and runs), schedules it, and
    /// opens its setup chat unless it already has one.
    @discardableResult
    func invite(from source: URL) throws -> Chat? {
        guard let m = BuddyManifest.load(from: source) else { throw InviteError.noManifest }
        try Self.install(m, from: source)
        schedule(m.name)
        if let sid = sessions[m.name], AppState.shared.buddy(sid) != nil {
            IMWindows.show(IMRef(key: sid))
            return nil
        }
        guard let agent = Backends.forNewChat else { throw InviteError.noAgent }
        let dir = Self.folder(m.name)
        let chat = Chat(ref: .fresh(agent: agent.id, cwd: dir.path))
        chat.screenName = m.screenName
        chat.send(Self.setupBrief(m, in: dir), display: "Set up \(m.screenName)", topic: m.screenName)
        IMWindows.show(chat)
        Task {
            guard await Handoff.wait(seconds: 120, until: { chat.sessionId != nil }), let sid = chat.sessionId else { return }
            self.sessions[m.name] = sid
            JSONFile.save(self.sessions, to: Self.sessionsFile)
            BuddyIcons.set(m.icon, for: sid)
            if let t = m.tint.flatMap(Tint.named) { Tints.keep(t, for: sid) }
            AppState.shared.setTitle(sid, to: m.summary)
        }
        return chat
    }

    /// Copies the buddy's folder into `code/` and writes its `run` script.
    nonisolated static func install(_ m: BuddyManifest, from source: URL) throws {
        let fm = FileManager.default
        let dir = folder(m.name), code = dir.appendingPathComponent("code")
        try fm.createDirectory(at: dir.appendingPathComponent("state"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("runs"), withIntermediateDirectories: true)
        if source.standardizedFileURL != code.standardizedFileURL {
            if fm.fileExists(atPath: code.path) { try fm.removeItem(at: code) }
            try fm.copyItem(at: source, to: code)
        }
        let runner = dir.appendingPathComponent("run")
        try runScript(m, in: dir).write(to: runner, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: runner.path)
    }

    /// What the agent is told when the setup chat opens.
    nonisolated static func setupBrief(_ m: BuddyManifest, in dir: URL) -> String {
        let runner = AgentCLI.quote([dir.appendingPathComponent("run").path])
        let run = runner + " manual", test = runner + " test"
        return Handoff.message(marker, shown: "Set up \(m.screenName)", body: """
        You are \(m.screenName), a buddy the person invited into SIM: \(m.summary)

        Your folder is \(dir.path). Work there:
        - code/SKILL.md has your instructions. Read it now and follow its Setup section one step at a time, asking the person with choices blocks.
        - The person only sees this chat. Before each step, send one short message saying what you're about to do and what, if anything, they'll need to do; then do it. Never open a window or start something that needs them without saying so first.
        - Save their answers in settings.json. A "schedule" key there, like {"hours": [0, 1, 2], "minute": 0}, sets when SIM runs you; SIM picks up changes within a minute.
        - To run now: `\(run)`; for setup's test run, `\(test)` (a buddy keeps that run small). It prints nothing; the run's files are in the newest runs/<time>/ folder (output.log, result.json).
        - Scheduled runs happen without you, and SIM posts what they report in this chat. When asked about a run, read runs.jsonl and that run's output.log.
        - Never ask for or type passwords or one-time codes; the person signs in themselves.
        """)
    }

    /// The marker of the setup message, so the chat shows a short line for it.
    nonisolated static let marker = "[SIM buddy]"

    /// Runs the buddy once in the background and leaves the run's files for SIM.
    /// A run already going makes this one exit quietly.
    nonisolated static func runScript(_ m: BuddyManifest, in dir: URL) -> String {
        let path = AgentCLI.environment["PATH"] ?? "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        return """
        #!/bin/zsh
        # Written by SIM: runs this buddy once and leaves the result in runs/ for SIM to report.
        B=${0:A:h}
        export PATH=\(AgentCLI.quote([path]))
        R="$B/runs/$(date +%Y%m%d-%H%M%S)-$$"
        mkdir -p "$R" "$B/state"
        print -r -- "${1:-manual}" > "$R/reason"
        cd "$B/code" || exit 1
        BUDDY_HOME="$B" BUDDY_SETTINGS="$B/settings.json" BUDDY_STATE="$B/state" BUDDY_RESULT="$R/result.json" \\
          BUDDY_REASON="${1:-manual}" /usr/bin/lockf -t 0 "$B/.lock" \(AgentCLI.quote(m.run)) > "$R/output.log" 2>&1
        s=$?
        if [ $s -eq 75 ]; then rm -rf "$R"; exit 0; fi
        print $s > "$R/exit.tmp" && mv "$R/exit.tmp" "$R/exit"
        """
    }

    // MARK: Schedule

    /// The manifest's schedule unless settings replace it with a valid one.
    nonisolated static func currentSchedule(_ name: String, manifest m: BuddyManifest) -> BuddySchedule {
        struct Settings: Decodable { var schedule: BuddySchedule? }
        let url = folder(name).appendingPathComponent("settings.json")
        if let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Settings.self, from: d).schedule, s.valid {
            return s
        }
        return m.schedule
    }

    nonisolated static func label(_ name: String) -> String { "\(Bundle.main.bundleIdentifier ?? "sim").buddy.\(name)" }

    /// The launchd job that runs it: in the background, at low priority, never in front.
    nonisolated static func job(_ name: String, schedule: BuddySchedule) -> [String: Any] {
        let dir = folder(name)
        return [
            "Label": label(name),
            "ProgramArguments": ["/bin/zsh", dir.appendingPathComponent("run").path, "scheduled"],
            "StartCalendarInterval": schedule.hours.sorted().map { ["Hour": $0, "Minute": schedule.minute] },
            "ProcessType": "Background",
            "LowPriorityIO": true,
            "StandardOutPath": dir.appendingPathComponent("launchd.log").path,
            "StandardErrorPath": dir.appendingPathComponent("launchd.log").path,
        ]
    }

    /// Writes and loads the job when it changed.
    private func schedule(_ name: String) {
        guard Paths.sandbox == nil, let m = manifest(name) else { return }
        let plist = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Self.label(name)).plist")
        guard let data = try? PropertyListSerialization.data(
            fromPropertyList: Self.job(name, schedule: Self.currentSchedule(name, manifest: m)), format: .xml, options: 0)
        else { return }
        if (try? Data(contentsOf: plist)) == data { return }
        do {
            try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: plist, options: .atomic)
        } catch {
            return Log.info("buddies: couldn't write \(name)'s schedule: \(error.localizedDescription)")
        }
        let domain = "gui/\(getuid())"
        Self.launchctl(["bootout", "\(domain)/\(Self.label(name))"])
        let ok = Self.launchctl(["bootstrap", domain, plist.path])
        Log.info("buddies: scheduled \(name)\(ok ? "" : " (launchctl failed)")")
    }

    @discardableResult
    private nonisolated static func launchctl(_ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    // MARK: Runs

    /// Finished runs not reported yet, oldest first. Each is appended to `runs.jsonl`
    /// and marked, so it's collected once. Keeps the newest 50 run folders.
    nonisolated static func collect(_ name: String) -> [BuddyRun] {
        let fm = FileManager.default
        let dir = folder(name), runs = dir.appendingPathComponent("runs")
        let ids = ((try? fm.contentsOfDirectory(atPath: runs.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        var found: [BuddyRun] = []
        for id in ids {
            let r = runs.appendingPathComponent(id)
            let exitFile = r.appendingPathComponent("exit"), mark = r.appendingPathComponent("reported")
            guard !fm.fileExists(atPath: mark.path),
                  let code = (try? String(contentsOf: exitFile, encoding: .utf8)).flatMap({ Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) })
            else { continue }
            let ended = (try? fm.attributesOfItem(atPath: exitFile.path)[.modificationDate] as? Date) ?? Date()
            let reason = (try? String(contentsOf: r.appendingPathComponent("reason"), encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "manual"
            var result = (try? Data(contentsOf: r.appendingPathComponent("result.json")))
                .flatMap { try? JSONDecoder().decode(BuddyRunResult.self, from: $0) } ?? BuddyRunResult()
            if code != 0, result == BuddyRunResult() {
                let output = (try? String(contentsOf: r.appendingPathComponent("output.log"), encoding: .utf8)) ?? ""
                let last = output.split(whereSeparator: \.isNewline).last.map(String.init) ?? "no output"
                result.message = "This run failed (exit \(code)): \(last)"
                result.alert = result.message
            }
            let run = BuddyRun(id: id, reason: reason, started: started(id) ?? ended, ended: ended, exit: code, result: result)
            append(run, to: dir.appendingPathComponent("runs.jsonl"))
            fm.createFile(atPath: mark.path, contents: nil)
            found.append(run)
        }
        for old in ids.dropLast(50) { try? fm.removeItem(at: runs.appendingPathComponent(old)) }
        return found
    }

    private nonisolated static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private nonisolated static func append(_ run: BuddyRun, to file: URL) {
        guard var d = try? encoder.encode(run) else { return }
        d.append(UInt8(ascii: "\n"))
        if let h = try? FileHandle(forWritingTo: file) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: d)
        } else {
            try? d.write(to: file)
        }
    }

    /// A run folder's name starts with its start time.
    nonisolated static func started(_ id: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.date(from: String(id.prefix(15)))
    }

    /// Every finished run of the buddy, oldest first.
    nonisolated static func runs(_ name: String) -> [BuddyRun] {
        guard let d = try? Data(contentsOf: folder(name).appendingPathComponent("runs.jsonl")) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return d.split(separator: UInt8(ascii: "\n")).compactMap { try? dec.decode(BuddyRun.self, from: Data($0)) }
    }

    /// The chat lines for a buddy's scheduled runs, for the chat with `sessionId`.
    /// Only scheduled runs: the agent that started any other reports it itself.
    nonisolated static func reports(for sessionId: String) -> [ChatLine] {
        guard let name = loadSessions().first(where: { $0.value == sessionId })?.key else { return [] }
        return runs(name).compactMap { r in
            guard r.reason == "scheduled", let text = r.line else { return nil }
            return ChatLine(kind: .agent, text: text, at: r.ended)
        }
    }

    /// Posts a collected run in its chat and sends its alert.
    private func report(_ run: BuddyRun, from name: String) {
        Log.info("buddies: \(name) run \(run.id) (\(run.reason)) exit \(run.exit)")
        guard run.reason == "scheduled", let sid = sessions[name] else { return }
        if let text = run.line { Chat.live(sid)?.report(ChatLine(kind: .agent, text: text, at: run.ended)) }
        let screenName = ScreenNames.name(for: sid) ?? manifest(name)?.screenName ?? name
        if let q = run.result.question {
            DoneAlerts.shared.tell(DoneAlerts.note(sid, screenName, question: q))
        } else if let a = run.result.alert {
            DoneAlerts.shared.tell(DoneAlerts.note(sid, screenName, message: a))
        }
    }
}
