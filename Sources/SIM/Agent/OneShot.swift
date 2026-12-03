import Foundation

/// One-shot prompts through the `claude` CLI with no tools and no saved
/// session. The system prompt is passed via environment to avoid shell
/// quoting; input is written to stdin. Returns nil on failure or empty output.
enum OneShot {
    static func ask(system: String, model: String = "haiku", input: String) async -> String? {
        if Paths.sandbox != nil { return nil }
        return await withCheckedContinuation { cont in
            let p = AgentCLI.process("-p --model \(model) --no-session-persistence --tools '' --system-prompt \"$SIM_SYSTEM\"")
            p.environment?["SIM_SYSTEM"] = system
            p.currentDirectoryURL = FileManager.default.temporaryDirectory
            let inPipe = Pipe(), outPipe = Pipe()
            p.standardInput = inPipe
            p.standardOutput = outPipe
            p.standardError = FileHandle.nullDevice
            // Drain continuously so a long reply can't fill the pipe buffer.
            let out = DataBox()
            outPipe.fileHandleForReading.readabilityHandler = { h in out.append(h.availableData) }
            p.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                out.append(outPipe.fileHandleForReading.readDataToEndOfFile())
                let all = out.value
                let text = String(decoding: all, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                cont.resume(returning: proc.terminationStatus == 0 && !text.isEmpty ? text : nil)
            }
            do {
                try p.run()
                inPipe.fileHandleForWriting.write(Data(input.utf8))
                try? inPipe.fileHandleForWriting.close()
            } catch {
                cont.resume(returning: nil)
            }
        }
    }
}

/// Thread-safe byte buffer for pipe readers.
final class DataBox: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    var value: Data { lock.lock(); defer { lock.unlock() }; return data }
}
