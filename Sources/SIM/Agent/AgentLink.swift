import Darwin
import Foundation
import SIMCore

/// A long-running agent process in stream-json mode, one per IM window.
/// It lives across messages; stopping it is safe because the next `start`
/// resumes the saved session.
@MainActor
final class AgentLink: AgentSession {
    /// Lets the live-session check tell SIM's chats from terminal sessions.
    static var ownPids: Set<Int32> = []

    /// Call at quit, where `onDisappear` and `deinit` don't run.
    static func stopAll() {
        for pid in ownPids { kill(pid, SIGTERM) }
        ownPids.removeAll()
    }

    /// Prefix of SIM's system prompt; identifies a SIM chat in a process's args.
    private nonisolated static let marker = Data(Choices.systemPrompt.prefix(40).utf8)

    /// A SIM chat orphaned by a previous app run: reparented to launchd and
    /// started with SIM's system prompt.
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

    private var process: Process?
    private var stdin: FileHandle?
    /// Bumped on every start and stop so output from an old process is ignored.
    private var generation = 0
    /// Writes happen off the main thread: a large message must not block the UI.
    private let writer = DispatchQueue(label: "sim.agent.stdin")
    private var buffer = Data()
    private var stderrTail = ""
    /// A helper whose turn has ended still counts as running while
    /// background work it started does, hence the parent links.
    private var agentNames: [String: String] = [:]
    private var parentTask: [String: String] = [:]
    private let onEvent: (AgentEvent) -> Void
    /// The CLI replays every user message; these ids mark SIM's own echoes.
    private var sentIds: Set<String> = []
    private var pending: [String: CheckedContinuation<ControlReply, Never>] = [:]

    enum ControlReply: Sendable {
        case ok(Data)
        case failed(String)
    }

    init(onEvent: @escaping (AgentEvent) -> Void) { self.onEvent = onEvent }

    var isRunning: Bool { process?.isRunning == true }

    /// `name` becomes the session name other sessions see and message it by.
    /// A nil `model` leaves the CLI's default.
    func start(_ start: SessionStart) throws {
        let sessionId = start.resume, name = start.name, model = start.model
        stop()
        buffer = Data()
        stderrTail = ""
        agentNames = [:]
        parentTask = [:]
        sentIds = []
        generation += 1
        let gen = generation
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json",
                    "--verbose", "--replay-user-messages", "--include-partial-messages", "--dangerously-skip-permissions", "--chrome",
                    "--disallowed-tools", "AskUserQuestion",
                    "--append-system-prompt", Choices.systemPrompt]
        if let sessionId { args += ["--resume", sessionId] }
        if let name { args += ["--name", name] }
        args += Models.args(model)
        let p = AgentCLI.process(AgentCLI.quote(args))
        p.currentDirectoryURL = start.cwd

        let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = errPipe

        read(outPipe, generation: gen) { $0.consume($1) }
        read(errPipe, generation: gen) { $0.appendStderr($1) }
        p.terminationHandler = { [weak self] proc in
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            // Whatever was still in the pipes, e.g. the error text before a crash.
            let restOut = outPipe.fileHandleForReading.readDataToEndOfFile()
            let restErr = errPipe.fileHandleForReading.readDataToEndOfFile()
            let pid = proc.processIdentifier, status = proc.terminationStatus
            Task { @MainActor in
                AgentLink.ownPids.remove(pid)
                guard let self, self.generation == gen, self.process?.processIdentifier == pid else { return }
                self.consume(restOut)
                self.appendStderr(restErr)
                self.process = nil
                self.stdin = nil
                self.failPending("The agent stopped.")
                self.onEvent(.exited(status: status, stderr: self.stderrTail))
            }
        }
        try p.run()
        AgentLink.ownPids.insert(p.processIdentifier)   // zsh execs the CLI: same pid
        process = p
        stdin = inPipe.fileHandleForWriting
    }

    /// Hands each chunk from `pipe` to `sink` on the main actor, while `gen` is current.
    private func read(_ pipe: Pipe, generation gen: Int,
                      _ sink: @escaping @MainActor @Sendable (AgentLink, Data) -> Void) {
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            Task { @MainActor in
                guard let self, self.generation == gen else { return }
                sink(self, d)
            }
        }
    }

    /// Text alone, or a text block followed by one image block per picture.
    static func content(_ input: AgentInput) -> Any {
        guard !input.images.isEmpty else { return input.text }
        return [["type": "text", "text": input.text]] + input.images.map { i -> [String: Any] in
            ["type": "image", "source": ["type": "base64", "media_type": i.mime, "data": i.data.base64EncodedString()]]
        }
    }

    @discardableResult
    func send(_ input: AgentInput) -> String {
        let content = Self.content(input)
        let id = UUID().uuidString.lowercased()
        sentIds.insert(id)
        let msg: [String: Any] = ["type": "user", "uuid": id, "message": ["role": "user", "content": content]]
        guard let data = try? JSONSerialization.data(withJSONObject: msg) else { return id }
        writeLine(data)
        return id
    }

    /// Returns the CLI's error message on failure.
    func enableRemoteControl() async -> String? {
        await failure(["subtype": "remote_control", "enabled": true])
    }

    func interrupt() { request(["subtype": "interrupt"]) }

    func setModel(_ alias: String?) async -> ModelSwitch {
        switch await control(["subtype": "set_model", "model": alias ?? "default"]) {
        case .ok(let data):
            let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            return .switched(running: reply?["model"] as? String)
        case .failed(let why):
            Log.info("set_model failed (\(why))")
            return .needsRestart
        }
    }

    func connections() async -> Result<[MCPServer], ConnectionError> {
        switch await control(["subtype": "mcp_status"]) {
        case .ok(let json): .success(MCPServer.list(from: json) ?? [])
        case .failed(let why): .failure(ConnectionError(message: why))
        }
    }

    func setConnection(_ name: String, enabled: Bool) async -> String? {
        await failure(["subtype": "mcp_toggle", "serverName": name, "enabled": enabled])
    }

    func reconnect(_ name: String) async -> String? {
        await failure(["subtype": "mcp_reconnect", "serverName": name])
    }

    /// The control request's error, or nil once it succeeds.
    private func failure(_ request: [String: Any]) async -> String? {
        if case .failed(let why) = await control(request) { return why }
        return nil
    }

    func rename(_ name: String) {
        request(["subtype": "rename_session", "title": name, "source": "host"])
    }

    /// Fire-and-forget; see `control` to await the reply.
    private func request(_ request: [String: Any]) { write(control: request) }

    /// Fails if the process isn't running or exits before replying.
    private func control(_ request: [String: Any]) async -> ControlReply {
        guard stdin != nil else { return .failed("The agent isn't running.") }
        let id = UUID().uuidString
        return await withCheckedContinuation { cont in
            pending[id] = cont
            write(control: request, id: id)
        }
    }

    private func write(control request: [String: Any], id: String = UUID().uuidString) {
        let req: [String: Any] = ["type": "control_request", "request_id": id, "request": request]
        guard let data = try? JSONSerialization.data(withJSONObject: req) else { return }
        writeLine(data)
    }

    /// Fails quietly if the process has gone; SIGPIPE is ignored app-wide, so it can't crash.
    private func writeLine(_ data: Data) {
        guard let handle = stdin else { return }
        writer.async { try? handle.write(contentsOf: data + Data("\n".utf8)) }
    }

    private func appendStderr(_ d: Data) {
        guard !d.isEmpty else { return }
        stderrTail = String((stderrTail + String(decoding: d, as: UTF8.self)).suffix(2000))
    }

    private func failPending(_ message: String) {
        let waiting = pending
        pending = [:]
        for cont in waiting.values { cont.resume(returning: .failed(message)) }
    }

    func stop() {
        guard let p = process else { return }
        generation += 1
        process = nil
        stdin = nil
        failPending("The agent stopped.")
        if p.isRunning { p.terminate() }
    }

    /// Names of top-level background work (helpers and shell commands) that is still running,
    /// counting work a helper started as part of that helper.
    private func liveAgents(_ running: [String]) -> [String] {
        var live: [String] = []
        for id in running {
            var top = id
            var seen: Set<String> = [id]
            while let p = parentTask[top], seen.insert(p).inserted { top = p }
            if agentNames[top] != nil, !live.contains(top) { live.append(top) }
        }
        return live.compactMap { agentNames[$0] }
    }

    func consume(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            onEvent(.output)
            switch obj["type"] as? String {
            case "system":
                switch obj["subtype"] as? String {
                case "init":
                    if let sid = obj["session_id"] as? String {
                        onEvent(.started(sessionId: sid, model: obj["model"] as? String))
                    }
                case "task_started":
                    guard let id = obj["task_id"] as? String else { break }
                    if let parent = obj["parent_task_id"] as? String { parentTask[id] = parent }
                    if agentNames[id] == nil { agentNames[id] = obj["description"] as? String ?? "Working" }
                case "background_tasks_changed":
                    let tasks = obj["tasks"] as? [[String: Any]] ?? []
                    for t in tasks {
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
            case "rate_limit_event":
                if let info = obj["rate_limit_info"] as? [String: Any], let l = UsageLimits(info: info) {
                    onEvent(.limits(l))
                }
            case "assistant":
                if obj["parent_tool_use_id"] is String { continue } // subagent output
                onEvent(.items(Transcript.assistantItems(obj)))
            case "user":
                if let text = remoteText(obj) { onEvent(.remoteMessage(text)) }
            case "result":
                let isError = obj["is_error"] as? Bool == true, text = obj["result"] as? String
                onEvent(.finished(isError: isError, text: text, authExpired: isError && Self.isAuthError(text)))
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

    /// Whether a failed turn's message says the sign-in lapsed.
    static func isAuthError(_ text: String?) -> Bool {
        let low = (text ?? "").lowercased()
        return low.contains("login") || low.contains("log in") || low.contains("auth") || low.contains("401")
    }

    /// Text of a replayed human message that didn't come from SIM.
    private func remoteText(_ obj: [String: Any]) -> String? {
        guard obj["isReplay"] as? Bool == true, obj["isSynthetic"] as? Bool != true,
              !(obj["parent_tool_use_id"] is String) else { return nil }
        if let id = obj["uuid"] as? String, sentIds.remove(id) != nil { return nil }
        guard (obj["origin"] as? [String: Any])?["kind"] as? String == "human",
              let message = obj["message"] as? [String: Any] else { return nil }
        let t = Transcript.textParts(message).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    isolated deinit { stop() }
}
