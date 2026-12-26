import Foundation
import os

/// Runs an agent's CLI through a login shell. The usual install folders are
/// appended to PATH because Dock-launched apps get launchd's bare PATH and
/// `zsh -l` skips ~/.zshrc.
enum AgentCLI {
    nonisolated static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        // Inherited agent session markers can change how a CLI runs (no saved transcript).
        let prefixes = Backends.all.flatMap(\.scrubbedEnvPrefixes)
        for k in env.keys where prefixes.contains(where: k.hasPrefix) { env[k] = nil }
        env[SIMProcesses.markerKey] = "1"
        env["PATH"] = (installFolders + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        return env
    }

    /// Where agent CLIs are usually installed, in PATH order.
    nonisolated static var installFolders: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin"] + Backends.all.flatMap(\.cliFolders) + ["/opt/homebrew/bin", "/usr/local/bin"]
    }

    /// `quotedArgs` must already be shell-quoted (see `quote`).
    nonisolated static func process(_ command: String, _ quotedArgs: String) -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "exec \(quote([command])) \(quotedArgs)"]
        p.environment = environment
        spawned.withLockUnchecked { $0.add(p) }
        return p
    }

    /// Every process made here, so quitting can stop them all.
    private nonisolated static let spawned = OSAllocatedUnfairLock(uncheckedState: NSHashTable<Process>.weakObjects())

    /// Call at quit.
    nonisolated static func terminateAll() {
        spawned.withLockUnchecked { table in for p in table.allObjects where p.isRunning { p.terminate() } }
    }

    /// Runs the CLI to completion and returns its exit status and stdout
    /// (plus stderr when `mergeStderr`). Stopped after `timeout` seconds.
    nonisolated static func run(_ command: String, _ quotedArgs: String, input: Data? = nil, mergeStderr: Bool = false,
                                cwd: URL? = nil, extraEnv: [String: String] = [:], timeout: TimeInterval,
                                onOutput: (@Sendable (Data) -> Void)? = nil) async -> (status: Int32, output: Data) {
        let p = process(command, quotedArgs)
        for (k, v) in extraEnv { p.environment?[k] = v }
        if let cwd { p.currentDirectoryURL = cwd }
        let out = Pipe(), inPipe = Pipe()
        p.standardOutput = out
        p.standardError = mergeStderr ? out : FileHandle.nullDevice
        p.standardInput = input == nil ? FileHandle.nullDevice : inPipe
        do { try p.run() } catch { return (127, Data()) }
        let box = ProcessBox(p)
        if let input {
            let h = inPipe.fileHandleForWriting
            DispatchQueue.global().async {
                try? h.write(contentsOf: input)
                try? h.close()
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if box.process.isRunning { box.process.terminate() }
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                DispatchQueue.global().async {
                    // One reader to the end of the stream keeps the pipe drained.
                    var data = Data()
                    let h = out.fileHandleForReading
                    if let onOutput {
                        while case let chunk = h.availableData, !chunk.isEmpty {
                            data.append(chunk)
                            onOutput(chunk)
                        }
                    } else {
                        data = h.readDataToEndOfFile()
                    }
                    box.process.waitUntilExit()
                    cont.resume(returning: (box.process.terminationStatus, data))
                }
            }
        } onCancel: {
            if box.process.isRunning { box.process.terminate() }
        }
    }

    nonisolated static func quote(_ args: [String]) -> String {
        args.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
    }

    /// Terminal output as plain lines: escape sequences, control characters and blanks removed.
    nonisolated static func plainLines(_ s: String) -> [String] {
        let noEscapes = s.replacingOccurrences(of: #"\x{1B}\][^\x{07}\x{1B}]*(?:\x{07}|\x{1B}\\)|\x{1B}\[[0-9;?]*[A-Za-z]|\^D"#,
                                               with: "", options: .regularExpression)
        return noEscapes.components(separatedBy: .newlines)
            .map { String($0.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// Lets a `Process` cross into background closures; only `isRunning`,
/// `terminate` and `waitUntilExit` are used there, which are thread-safe.
private final class ProcessBox: @unchecked Sendable {
    let process: Process
    init(_ process: Process) { self.process = process }
}
