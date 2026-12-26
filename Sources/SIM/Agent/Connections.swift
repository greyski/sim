import Foundation

/// A tool server (MCP) connection as an agent reports it.
struct MCPServer: Identifiable, Equatable {
    /// Where a server is set up, which decides whether SIM can remove it.
    enum Origin: Equatable {
        /// For every folder; SIM added it or can remove it.
        case everywhere
        /// For one folder only.
        case folder
        /// A connector on the agent account, managed on its website.
        case account
        /// Added by the agent itself for this session, like a browser tool.
        case session
    }

    let name: String
    /// "connected", "pending", "failed", "needs-auth" or "disabled".
    let status: String
    let error: String?
    let origin: Origin?

    var id: String { name }

    init(name: String, status: String, error: String? = nil, origin: Origin? = nil) {
        self.name = name; self.status = status; self.error = error; self.origin = origin
    }
    var isConnected: Bool { status == "connected" }
    var isEnabled: Bool { status != "disabled" }
    /// Only servers set up for every folder can be removed here.
    var canRemove: Bool { origin == .everywhere }
    var note: String? {
        switch origin {
        case .account: "Account connector, managed online"
        case .folder: "Set up for one folder"
        default: nil
        }
    }
    var canReconnect: Bool { ["failed", "pending", "needs-auth"].contains(status) }

    var label: String {
        switch status {
        case "connected": "Connected"
        case "pending": "Connecting…"
        case "failed": "Not connected"
        case "needs-auth": "Needs sign-in"
        case "disabled": "Off"
        default: status.capitalized
        }
    }
}

/// Adds, removes and signs in to an agent's tool servers (MCP). Status and
/// on/off go through each running `AgentSession` instead.
protocol ToolServerConfig: Sendable {
    /// The agent's built-in browser server, tallied in diagnostics; nil if it has none.
    var browserServer: String? { get }
    /// Adds a server for every chat; `target` is a URL or a command line. Returns why it couldn't.
    func add(name: String, target: String) async -> String?
    func remove(_ name: String) async -> String?
    /// Finishes in the browser: `open` gets the sign-in page as soon as it's known,
    /// and the agent's CLI must not open one itself. Returns why it didn't; cancel the task to give up.
    func signIn(_ name: String, open: @escaping @Sendable (URL) -> Void) async -> String?
}
