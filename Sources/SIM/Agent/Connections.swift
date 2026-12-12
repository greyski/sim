import Foundation

/// An MCP server connection as reported by the CLI's `mcp_status`.
struct MCPServer: Identifiable, Equatable, Decodable {
    let name: String
    /// "connected", "pending", "failed", "needs-auth" or "disabled".
    let status: String
    let error: String?
    /// Where it's configured ("user", "project", "dynamic"...).
    let scope: String?

    var id: String { name }

    init(name: String, status: String, error: String? = nil, scope: String? = nil) {
        self.name = name; self.status = status; self.error = error; self.scope = scope
    }
    var isConnected: Bool { status == "connected" }
    var isEnabled: Bool { status != "disabled" }
    /// Only user-scope servers apply to all folders, so only those can be removed here.
    var canRemove: Bool { scope == "user" }
    var origin: String? {
        switch scope {
        case "claudeai": "Account connector, managed online"
        case "project", "local": "Set up for one folder"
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

    /// Decodes an `mcp_status` reply payload.
    static func list(from json: Data) -> [MCPServer]? {
        struct Reply: Decodable { let mcpServers: [MCPServer] }
        return (try? JSONDecoder().decode(Reply.self, from: json))?.mcpServers
    }
}
