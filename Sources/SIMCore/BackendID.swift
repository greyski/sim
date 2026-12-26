import Foundation

/// Which agent a chat runs on, like "claude". Fixed when the chat starts.
public struct BackendID: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let claude = BackendID(rawValue: "claude")
}

/// Something an agent can do natively. Where one is missing SIM emulates the
/// feature, or, for data only the agent's service has (like usage limits), leaves it out.
public enum AgentCapability: String, Codable, CaseIterable, Sendable {
    /// Picks up a saved chat by id.
    case resume
    /// Changes model without restarting.
    case liveModelSwitch
    /// Takes a message while it's working.
    case steer
    case interrupt
    case backgroundTasks
    case usageLimits
    /// Manages tool servers (MCP) itself.
    case mcp
    /// Its own remote access, beside SIM's relay.
    case remoteControl
    /// Answers from a copy of a session while the session works.
    case sideAnswers
    case images
    /// Keeps notes later chats in the same folder read, so Delete with Summary can save one.
    case memory
}

/// An agent the Mac drives, for the phone.
public struct AgentInfo: Codable, Hashable, Sendable {
    public var id: String
    /// Like "Claude".
    public var name: String
    /// New chats need a signed-in agent; chats on a signed-out one are read-only.
    public var signedIn: Bool
    /// `AgentCapability` raw values; unknown ones from newer Macs are kept as strings.
    public var capabilities: [String]
    /// Its mark, drawn as a `Silhouette` in its chats' model pill and in pickers.
    public var icon: String?
    /// The models its chats can pick, in menu order; nil from older Macs.
    public var models: [AgentModel]?
    /// Its default model's alias; empty means the CLI's own default.
    public var defaultModel: String?

    public init(id: String, name: String, signedIn: Bool, capabilities: [String], icon: String? = nil,
                models: [AgentModel]? = nil, defaultModel: String? = nil) {
        self.icon = icon
        self.models = models
        self.defaultModel = defaultModel
        self.id = id
        self.name = name
        self.signedIn = signedIn
        self.capabilities = capabilities
    }
}
