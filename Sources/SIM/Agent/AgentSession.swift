import Foundation
import SIMCore

/// What a running agent tells its chat.
enum AgentEvent {
    /// `model` is the full id the agent runs, e.g. "provider-model-5-5".
    case started(sessionId: String, model: String?)
    /// Reply text and tool steps from the agent (not its helpers).
    case items([AgentItem])
    /// `authExpired` means the agent needs signing in again.
    case finished(isError: Bool, text: String?, authExpired: Bool)
    case exited(status: Int32, stderr: String)
    /// `total` includes background shells, not just helper agents.
    case backgroundTasks(agents: [String], total: Int)
    /// The agent follows up with a new turn.
    case taskFinished
    /// Any sign of life from the agent, down to a single streamed token.
    case output
    /// A message typed elsewhere (e.g. over a vendor's remote) that the agent is now answering.
    case remoteMessage(String)
    /// How much of the account's usage allowance is spent.
    case limits(UsageLimits)
}

/// A message for the agent: text plus any pictures to show it.
struct AgentInput {
    struct Image {
        var data: Data
        var mime: String
    }

    var text: String
    var images: [Image] = []

    /// Largest picture handed to an agent inline; bigger ones go by path only.
    static let maxImage = 5_000_000
    private static let imageTypes = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg",
                                     "gif": "image/gif", "webp": "image/webp"]

    /// `text`, with each attached picture small enough to show inline.
    init(_ text: String, files: [URL] = []) {
        self.text = text
        images = files.compactMap { f in
            guard let mime = Self.imageTypes[f.pathExtension.lowercased()],
                  let size = try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Self.maxImage,
                  let d = try? Data(contentsOf: f) else { return nil }
            return Image(data: d, mime: mime)
        }
    }
}

/// Where and how a session starts.
struct SessionStart {
    var cwd: URL
    /// A saved session to continue, or nil for a new one.
    var resume: String?
    /// The name other sessions see it by, when the agent has such a thing.
    var name: String?
    /// The model alias, or nil for the agent's default.
    var model: String?
}

/// How a model switch went.
enum ModelSwitch {
    /// Takes effect from the next turn; `running` is the full id now in use, when known.
    case switched(running: String?)
    /// The agent can't switch in place; restart it to change models.
    case needsRestart
}

/// One running conversation with an agent. Each agent's adapter implements this;
/// a chat talks to its agent only through it.
@MainActor
protocol AgentSession: AnyObject {
    var isRunning: Bool { get }
    func start(_ start: SessionStart) throws
    /// Returns the id the agent's echo of this message will carry; agents that
    /// don't echo messages return any fresh id.
    @discardableResult func send(_ input: AgentInput) -> String
    /// Ends the current turn but keeps the session running.
    func interrupt()
    func stop()
    /// Renames the session where other sessions can see it; a no-op for agents without names.
    func rename(_ name: String)
    /// Nil goes back to the agent's default.
    func setModel(_ alias: String?) async -> ModelSwitch
    /// Makes the session reachable from the vendor's own remote, if it has one.
    /// Returns why it couldn't, or nil.
    func enableRemoteControl() async -> String?
    /// The tool servers (MCP) the session sees, or why they couldn't be read.
    func connections() async -> Result<[MCPServer], ConnectionError>
    /// Returns why it couldn't, or nil.
    func setConnection(_ name: String, enabled: Bool) async -> String?
    func reconnect(_ name: String) async -> String?
}

struct ConnectionError: Error {
    let message: String
}
