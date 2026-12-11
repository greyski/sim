import Darwin
import Foundation

/// A running `claude -p` process in stream-json mode, one per IM window.
///
/// The process stays alive between messages, so a conversation keeps one
/// process; stopping it is safe because the session is saved and the next
/// `start` resumes it. Messages and control requests are written to stdin as
/// JSON lines; stdout lines are decoded into `Event`s (helper-agent output is
/// dropped), and control replies resume the matching `control` call.
///
/// Each process is started with Chrome turned on and, once known, the chat's
/// screen name as its session name, which is the name other sessions see and
/// message it by. Messages carry an id so their echoes (the CLI replays every
/// user message) can be told from messages typed elsewhere, such as in the
/// Claude app over Remote Control; those arrive as `remoteMessage`. Every PID it starts is tracked in `ownPids` so the app can tell
/// its own chats from sessions running elsewhere and stop them all at quit.
///
/// Main-actor isolated; pipe and termination callbacks hop to the main actor.
@MainActor
final class AgentLink {
    /// PIDs of agent processes SIM itself runs, so the live-session check
    /// can tell SIM's chats from terminal sessions.
    static var ownPids: Set<Int32> = []

    /// Stops every agent process this app started. Call at quit, where
    /// `onDisappear` and `deinit` don't run.
    static func stopAll() {
        for pid in ownPids { kill(pid, SIGTERM) }
        ownPids.removeAll()
    }

    /// Start of SIM's appended system prompt: marks a process as a SIM chat.
    private nonisolated static let marker = Data(Choices.systemPrompt.prefix(40).utf8)

    /// True for a SIM chat process whose SIM is gone: reparented to launchd
    /// (ppid 1) and started with SIM's system prompt. Terminal sessions and
    /// other `claude -p` jobs don't match.
    nonisolated static func isLeftoverSIMChat(_ pid: Int32) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_ppid == 1 else { return false }
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var len = 0
        guard sysctl(&mib, 3, nil, &len, nil, 0) == 0, len > 0 else { return false }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 3, &buf, &len, nil, 0) == 0 else { return false }
        return Data(buf[..<len]).range(of: marker) != nil
    }

    /// Session id known, an assistant message, end of a turn, or process exit.
    enum Event {
        case started(sessionId: String)
        case assistant([String: Any])
        case finished(isError: Bool, text: String?)
        case exited(status: Int32, stderr: String)
        /// Background tasks now running: helper agents by description, plus
        /// a count of all tasks (background shells included).
        case backgroundTasks(agents: [String], total: Int)
        /// A background task ended; the agent follows up with a new turn.
        case taskFinished
        /// A message the person typed somewhere else (the Claude app over
        /// Remote Control); the agent is now answering it.
        case remoteMessage(String)
    }

    private var process: Process?
    private var stdin: FileHandle?
    private var buffer = Data()
    private var stderrTail = ""
    /// Helper agents by task id, and which task started each task, from
    /// `task_started`. A helper whose own turn has ended still counts as
    /// running while background work it started does.
    private var agentNames: [String: String] = [:]
    private var parentTask: [String: String] = [:]
    private let onEvent: (Event) -> Void
    /// Ids of messages sent from SIM whose echo hasn't arrived yet.
    private var sentIds: Set<String> = []
    /// Control requests waiting for their reply, by request id.
    private var pending: [String: CheckedContinuation<ControlReply, Never>] = [:]

    /// The outcome of a control request: its response payload as JSON, or an error message.
    enum ControlReply: Sendable {
        case ok(Data)
        case failed(String)
    }

    init(onEvent: @escaping (Event) -> Void) { self.onEvent = onEvent }

    var isRunning: Bool { process?.isRunning == true }

    /// Starts the agent in `cwd`, resuming `sessionId` when given, under
    /// session name `name` when given.
    func start(cwd: URL, resume sessionId: String?, name: String? = nil) throws {
        stop()
        sentIds = []
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json",
                    "--verbose", "--replay-user-messages", "--dangerously-skip-permissions", "--chrome",
                    "--disallowed-tools", "AskUserQuestion",
                    "--append-system-prompt", Choices.systemPrompt]
        if let sessionId { args += ["--resume", sessionId] }
        if let name { args += ["--name", name] }
        let p = AgentCLI.process(AgentCLI.quote(args))
        p.currentDirectoryURL = cwd

        let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = errPipe

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            Task { @MainActor in self?.consume(d) }
        }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            Task { @MainActor in
                guard let self else { return }
                self.stderrTail = String((self.stderrTail + String(decoding: d, as: UTF8.self)).suffix(2000))
            }
        }
        p.terminationHandler = { [weak self] proc in
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            let pid = proc.processIdentifier, status = proc.terminationStatus
            Task { @MainActor in
                AgentLink.ownPids.remove(pid)
                guard let self, self.process?.processIdentifier == pid else { return }
                self.process = nil
                self.stdin = nil
                self.failPending("The agent stopped.")
                self.onEvent(.exited(status: status, stderr: self.stderrTail))
            }
        }
        try p.run()
        AgentLink.ownPids.insert(p.processIdentifier)   // zsh execs claude: same pid
        process = p
        stdin = inPipe.fileHandleForWriting
    }

    /// Sends a user message: plain text, or content blocks (text + images).
    /// Returns the message's id, which its echo carries.
    @discardableResult
    func send(_ content: Any) -> String {
        let id = UUID().uuidString.lowercased()
        sentIds.insert(id)
        let msg: [String: Any] = ["type": "user", "uuid": id, "message": ["role": "user", "content": content]]
        guard let data = try? JSONSerialization.data(withJSONObject: msg) else { return id }
        stdin?.write(data + Data("\n".utf8))
        return id
    }

    /// Puts this session on Remote Control, so it shows in the Claude app
    /// under its session name. Returns the CLI's reason when it can't.
    func enableRemoteControl() async -> String? {
        if case .failed(let why) = await control(["subtype": "remote_control", "enabled": true]) { return why }
        return nil
    }

    /// Ends the current turn via the CLI's interrupt control request, keeping
    /// the process running so the next message is answered right away.
    func interrupt() { write(control: ["subtype": "interrupt"], id: UUID().uuidString) }

    /// Sets the running session's name, the name other sessions see.
    func rename(_ name: String) {
        write(control: ["subtype": "rename_session", "title": name, "source": "host"], id: UUID().uuidString)
    }

    /// Sends a control request without waiting for its reply.
    func request(_ request: [String: Any]) { write(control: request, id: UUID().uuidString) }

    /// Sends a control request and waits for its reply. Fails at once when
    /// the process isn't running, and when it exits before replying.
    func control(_ request: [String: Any]) async -> ControlReply {
        guard stdin != nil else { return .failed("The agent isn't running.") }
        let id = UUID().uuidString
        return await withCheckedContinuation { cont in
            pending[id] = cont
            write(control: request, id: id)
        }
    }

    private func write(control request: [String: Any], id: String) {
        let req: [String: Any] = ["type": "control_request", "request_id": id, "request": request]
        guard let data = try? JSONSerialization.data(withJSONObject: req) else { return }
        stdin?.write(data + Data("\n".utf8))
    }

    private func failPending(_ message: String) {
        let waiting = pending
        pending = [:]
        for cont in waiting.values { cont.resume(returning: .failed(message)) }
    }

    /// Ends the process. The conversation is saved, so the next message
    /// resumes it.
    func stop() {
        guard let p = process else { return }
        process = nil
        stdin = nil
        failPending("The agent stopped.")
        if p.isRunning { p.terminate() }
    }

    /// Helpers that are running or have running descendants, in start order.
    private func liveAgents(_ running: [String]) -> [String] {
        var live: [String] = []
        for id in running {
            var cur: String? = id
            var seen: Set<String> = []
            while let c = cur, seen.insert(c).inserted {
                if agentNames[c] != nil, !live.contains(c) { live.append(c) }
                cur = parentTask[c]
            }
        }
        return live.compactMap { agentNames[$0] }
    }

    /// Splits buffered stdout into JSON lines and emits events.
    func consume(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            switch obj["type"] as? String {
            case "system":
                switch obj["subtype"] as? String {
                case "init":
                    if let sid = obj["session_id"] as? String { onEvent(.started(sessionId: sid)) }
                case "task_started":
                    guard let id = obj["task_id"] as? String else { break }
                    if let parent = obj["parent_task_id"] as? String { parentTask[id] = parent }
                    if obj["task_type"] as? String == "local_agent" {
                        agentNames[id] = obj["description"] as? String ?? "Working"
                    }
                case "background_tasks_changed":
                    let tasks = obj["tasks"] as? [[String: Any]] ?? []
                    for t in tasks where t["task_type"] as? String == "local_agent" {
                        if let id = t["task_id"] as? String, agentNames[id] == nil {
                            agentNames[id] = t["description"] as? String ?? "Working"
                        }
                    }
                    onEvent(.backgroundTasks(agents: liveAgents(tasks.compactMap { $0["task_id"] as? String }),
                                             total: tasks.count))
                case "task_notification" where obj["owned_by_subagent"] as? Bool != true:
                    onEvent(.taskFinished)
                default: break
                }
            case "assistant":
                if obj["parent_tool_use_id"] is String { continue } // subagent output
                onEvent(.assistant(obj))
            case "user":
                if let text = remoteText(obj) { onEvent(.remoteMessage(text)) }
            case "result":
                onEvent(.finished(isError: obj["is_error"] as? Bool == true, text: obj["result"] as? String))
            case "control_response":
                guard let r = obj["response"] as? [String: Any], let id = r["request_id"] as? String,
                      let cont = pending.removeValue(forKey: id) else { break }
                cont.resume(returning: r["subtype"] as? String == "success"
                            ? .ok((try? JSONSerialization.data(withJSONObject: r["response"] as? [String: Any] ?? [:])) ?? Data())
                            : .failed(r["error"] as? String ?? "The request failed."))
            default: break
            }
        }
    }

    /// The text of a replayed message the person typed somewhere else; nil
    /// for SIM's own echoes, tool results, helper and system messages.
    private func remoteText(_ obj: [String: Any]) -> String? {
        guard obj["isReplay"] as? Bool == true, obj["isSynthetic"] as? Bool != true,
              !(obj["parent_tool_use_id"] is String) else { return nil }
        if let id = obj["uuid"] as? String, sentIds.remove(id) != nil { return nil }
        guard (obj["origin"] as? [String: Any])?["kind"] as? String == "human",
              let message = obj["message"] as? [String: Any] else { return nil }
        let text: String
        if let s = message["content"] as? String {
            text = s
        } else {
            let blocks = message["content"] as? [[String: Any]] ?? []
            text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                .joined(separator: "\n")
        }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// Stops the process if the link is released without an explicit `stop()`.
    isolated deinit { stop() }
}
