import SIMCore
import SwiftUI

/// The Connections window: each agent's MCP servers, shared by that agent's chats.
/// State and actions live in `ConnectionStore`; its status processes run while the window is open.
struct ConnectionsView: View {
    private var store = ConnectionStore.shared
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ActionIcon(name: "electric_plug", fallback: "powerplug", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connections").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Shared by each agent's chats.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 10)

            FadingScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(store.agents, id: \.id) { AgentSection(agent: $0, store: store) }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Button("Add…") { adding = true }
                    .disabled(store.agents.isEmpty)
                Spacer()
                Button("Refresh") { Task { await store.refresh() } }
                    .disabled(store.loading)
            }
            .padding(16)
        }
        .frame(minWidth: 380, idealWidth: 420, minHeight: 320, idealHeight: 440)
        .navigationTitle("Connections")
        .simWindow(.utility)
        .sheet(isPresented: $adding) { AddConnectionSheet(store: store) }
        .task {
            store.windowOpen = true
            await store.refresh()
        }
        .onDisappear { store.stop() }
    }
}

/// One agent's connections under its name and mark.
private struct AgentSection: View {
    let agent: any AgentBackend
    let store: ConnectionStore

    var body: some View {
        let group = store.groups[agent.id]
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Silhouette(icon: agent.icon, color: Theme.ink, size: 16)
                Text(agent.name).font(.headline).foregroundStyle(Theme.ink)
            }
            if group?.servers.isEmpty ?? true {
                Text(store.loading ? "Checking…" : "No connections yet.").foregroundStyle(.secondary)
            }
            ForEach(group?.servers ?? []) { ConnectionRow(agent: agent.id, server: $0, store: store) }
            if let problem = group?.problem {
                Text(problem).font(.callout).foregroundStyle(.secondary).lineLimit(3)
            }
        }
    }
}

/// One connection: status dot, name, state, and the actions that apply.
private struct ConnectionRow: View {
    let agent: BackendID
    let server: MCPServer
    let store: ConnectionStore

    var body: some View {
        let key = ConnectionStore.key(agent, server.name)
        let busy = store.working.contains(key)
        let on = !store.isDisabled(agent, server.name)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(dot(on: on)).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(server.name).foregroundStyle(Theme.ink).lineLimit(1)
                Text(busy ? (store.signingIn == key ? "Finish signing in in your browser…" : "Working…") : detail(on: on))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if store.signingIn == key {
                    HStack(spacing: 10) {
                        if let page = store.signInPage {
                            Button("Open sign-in page") { LinkOpener.openNow(page) }
                        }
                        Button("Cancel") { store.cancelSignIn() }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                } else if on, !busy {
                    HStack(spacing: 10) {
                        if server.status == "needs-auth" {
                            Button("Sign In") { store.signIn(agent, server.name) }
                        } else if server.canReconnect {
                            Button("Reconnect") { store.reconnect(agent, server.name) }
                        }
                        if server.canRemove {
                            Button("Remove", role: .destructive) { store.remove(agent, server.name) }
                        }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { on }, set: { store.setEnabled(agent, server.name, $0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(busy)
                .help(on ? "Turn off for all of this agent's chats" : "Turn on for all of this agent's chats")
        }
    }

    private func dot(on: Bool) -> Color {
        guard on else { return .gray }
        switch server.status {
        case "connected": return .green
        case "pending": return .yellow
        default: return .red
        }
    }

    private func detail(on: Bool) -> String {
        var parts = [on ? server.label : "Off"]
        if on, let e = server.error { parts.append(e) }
        if let note = server.note { parts.append(note) }
        return parts.joined(separator: " · ")
    }
}

/// Adds a server for every chat on one agent: a name plus a web address or a command.
private struct AddConnectionSheet: View {
    let store: ConnectionStore
    @Environment(\.dismiss) private var dismiss
    @State private var agent: BackendID?
    @State private var name = ""
    @State private var target = ""
    @State private var problem: String?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Connection").font(.headline)
            if store.agents.count > 1 {
                Picker("Agent", selection: $agent) {
                    ForEach(store.agents, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            TextField("Name", text: $name)
            TextField("Web address or command", text: $target)
            Text("A web address like https://example.com/mcp, or the command that starts a local server. Chats already open get it the next time they start.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Add") {
                    guard let agent else { return }
                    saving = true
                    Task {
                        problem = await store.add(agent, name: name, target: target)
                        saving = false
                        if problem == nil { dismiss() }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(saving || agent == nil || name.isEmpty || target.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(18)
        .frame(width: 360)
        .onAppear { agent = agent ?? store.agents.first?.id }
    }
}
