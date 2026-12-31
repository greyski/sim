import Foundation
import Testing
@testable import SIM

extension Sandboxed {
    /// The CLI's connection status reply.
    @Suite struct ConnectionTests {
        @Test func decodesStatusReply() throws {
            let json = Data(#"{"mcpServers":[{"name":"browser","status":"failed","error":"Extension not reachable","scope":"dynamic"},{"name":"docs","status":"connected","config":{"type":"x"}}]}"#.utf8)
            let list = try #require(MCPServer.list(from: json))
            #expect(list.map(\.name) == ["browser", "docs"])
            #expect(list[0].canReconnect && !list[0].isConnected)
            #expect(list[1].isConnected && !list[1].canReconnect)
            #expect(list[0].label != list[1].label)
        }
    }
}
