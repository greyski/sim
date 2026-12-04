import SwiftUI

/// The chat's MCP connections (Chrome, connectors, local servers): each
/// one's state, with Reconnect for those that dropped and a switch to turn
/// one off or back on.
///
/// Shown in a popover from the composer's Connections button, or when the
/// person sends `/mcp`. Reading the list starts the agent if it isn't
/// running. While any server is still connecting, the list refreshes every
/// second for up to ten seconds.
struct ConnectionsView: View {
    let chat: Chat
    @State private var servers: [MCPServer]?
    @State private var problem: String?
    /// Servers with an action in flight.
    @State private var working: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connections").font(.headline)
            if let problem {
                Text(problem).foregroundStyle(.secondary)
            } else if let servers {
                if servers.isEmpty {
                    Text("No connections are set up for this chat.").foregroundStyle(.secondary)
                }
                ForEach(servers) { row($0) }
            } else {
                Text("Checking…").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Refresh") { Task { await load() } }
            }
        }
        .padding(14)
        .frame(width: 340)
        .task { await load(poll: true) }
    }

    private func row(_ s: MCPServer) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(color(s)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.name).lineLimit(1)
                Text(working.contains(s.name) ? "Working…" : (s.error.map { "\(s.label): \($0)" } ?? s.label))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if s.canReconnect {
                Button("Reconnect") { act(s.name) { await chat.reconnect(s.name) } }
                    .controlSize(.small)
                    .disabled(working.contains(s.name))
            }
            Toggle("", isOn: Binding(get: { s.isEnabled }, set: { on in
                act(s.name) { await chat.setEnabled(s.name, on) }
            }))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .disabled(working.contains(s.name))
            .help(s.isEnabled ? "Turn Off" : "Turn On")
        }
    }

    private func color(_ s: MCPServer) -> Color {
        switch s.status {
        case "connected": .green
        case "pending": .yellow
        case "disabled": .gray
        default: .red
        }
    }

    /// Runs an action on one server, then rereads the list.
    private func act(_ name: String, _ action: @escaping () async -> String?) {
        working.insert(name)
        Task {
            let error = await action()
            working.remove(name)
            await load(poll: true)
            if let error { problem = error }
        }
    }

    /// Reads the list; with `poll`, keeps rereading while a server is still connecting.
    private func load(poll: Bool = false) async {
        for attempt in 0..<(poll ? 10 : 1) {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
            switch await chat.connections() {
            case .success(let list):
                servers = list
                problem = nil
                if !list.contains(where: { $0.status == "pending" }) { return }
            case .failure(let e):
                problem = e.message
                return
            }
        }
    }
}
