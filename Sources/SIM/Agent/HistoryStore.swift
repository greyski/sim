import Foundation
import SIMCore

/// Where an agent's saved chats live: listing, reading and deleting them.
/// Called off the main thread.
protocol HistoryStore: Sendable {
    var backend: BackendID { get }
    /// Chats with a real message from the person, most recent first.
    func scan() -> [Buddy]
    /// Why a scan might find nothing: "missing", "unreadable", "empty" or "ok".
    func folderState() -> String
    func load(_ b: Buddy) -> [ChatLine]
    /// Removes the chat and anything kept beside it.
    func delete(_ b: Buddy, permanently: Bool) -> DeleteResult
    /// The full id of the model the chat last ran.
    func lastModel(_ b: Buddy) -> String?
    /// What the agent runs when no model is picked, as best it can tell.
    func defaultModel(recent: Buddy?) -> String?
}

struct DeleteResult {
    /// The chat itself is gone.
    var removed: Bool
    /// Files beside it that couldn't be removed.
    var leftovers: [String] = []
}

/// A running session of an agent.
struct LiveSession: Equatable, Sendable {
    var sessionId: String
    var pid: Int32
    var idle: Bool
}

/// Sessions an agent is running anywhere on this Mac, for telling when a chat is
/// open elsewhere (like a terminal). Called off the main thread.
protocol LiveRegistry: Sendable {
    /// A folder that changes whenever a session starts or stops, to watch.
    var watchFolder: URL? { get }
    /// Live sessions; leftover SIM processes from an earlier run are stopped, not listed.
    func live() -> [LiveSession]
}
