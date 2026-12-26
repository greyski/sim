import Darwin
import Foundation
import SIMCore

/// Chats the CLI saves: one .jsonl transcript per session under its projects folder,
/// with a side folder of tool outputs and helper transcripts.
struct ClaudeHistory: HistoryStore {
    let backend = BackendID.claude

    func scan() -> [Buddy] { SessionIndex.scan() }

    func folderState() -> String { SessionIndex.folderState() }

    func load(_ b: Buddy) -> [ChatLine] { Transcript.load(b.path) }

    func delete(_ b: Buddy, permanently: Bool) -> DeleteResult {
        let fm = FileManager.default
        let helpers = b.path.deletingPathExtension()   // <dir>/<session>/
        var failed: [String] = []
        for url in [b.path, helpers] where fm.fileExists(atPath: url.path) {
            do {
                if permanently { try fm.removeItem(at: url) }
                else { try fm.trashItem(at: url, resultingItemURL: nil) }
            } catch {
                Log.info("delete failed \(url.path): \(error)")
                failed.append(url.lastPathComponent)
            }
        }
        return DeleteResult(removed: !fm.fileExists(atPath: b.path.path), leftovers: failed)
    }

    func lastModel(_ b: Buddy) -> String? { ClaudeModels.lastModel(in: b.path) }

    func defaultModel(recent: Buddy?) -> String? {
        ClaudeModels.cliDefault(settings: ClaudeBackend.home.appendingPathComponent("settings.json"), recent: recent?.path)
    }
}

/// The CLI's registry: one small JSON file per running session.
struct ClaudeRegistry: LiveRegistry {
    var watchFolder: URL? { ClaudeBackend.sessions }

    func live() -> [LiveSession] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: ClaudeBackend.sessions, includingPropertiesForKeys: nil) else { return [] }
        var out: [LiveSession] = []
        for f in files where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let sid = obj["sessionId"] as? String,
                  let pid = (obj["pid"] as? NSNumber)?.int32Value else { continue }
            guard kill(pid, 0) == 0 || errno == EPERM else { continue }
            if SIMProcesses.isLeftoverSIMChat(pid) {
                kill(pid, SIGTERM)
                Log.info("stopped leftover SIM chat \(sid) (pid \(pid))")
                continue
            }
            out.append(LiveSession(sessionId: sid, pid: pid, idle: obj["status"] as? String == "idle"))
        }
        return out
    }
}
