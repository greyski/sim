import Foundation

extension MCPServer {
    /// Decodes the CLI's `mcp_status` reply payload.
    static func list(from json: Data) -> [MCPServer]? {
        struct Server: Decodable { let name: String; let status: String; let error: String?; let scope: String? }
        struct Reply: Decodable { let mcpServers: [Server] }
        return (try? JSONDecoder().decode(Reply.self, from: json))?.mcpServers.map {
            MCPServer(name: $0.name, status: $0.status, error: $0.error, origin: origin(scope: $0.scope))
        }
    }

    private static func origin(scope: String?) -> Origin? {
        switch scope {
        case "user": .everywhere
        case "project", "local": .folder
        case "claudeai": .account
        case "dynamic": .session
        default: nil
        }
    }
}
