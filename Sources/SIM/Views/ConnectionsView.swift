import SwiftUI

/// The Connections window: the MCP connections every chat shares, each with
/// its state, an on/off switch, and Reconnect, Sign In or Remove where they
/// apply, plus Add… for a new server.
///
/// Opened from Setup > Connections… in the Buddy List, or by sending `/mcp`
/// in a chat. All state and actions live in `ConnectionStore`; the window
/// starts its status process on appear and stops it on close.
struct ConnectionsView: View {
    private var store = ConnectionStore.shared
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ActionIcon(name: "connect", fallback: "powerplug", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connections").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Shared by every chat.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 10)

            FadingScrollView(fade: Classic.shared.on ? nil : Theme.body) {
                VStack(alignment: .leading, spacing: 12) {
                    if store.servers.isEmpty {
                        Text(store.loading ? "Checking…" : "No connections yet.").foregroundStyle(.secondary)
                    }
                    ForEach(store.servers) { ConnectionRow(server: $0, store: store) }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let problem = store.problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .padding(.horizontal, 16)
            }
            HStack {
                Button("Add…") { adding = true }
                Spacer()
                Button("Refresh") { Task { await store.refresh() } }
                    .disabled(store.loading)
            }
            .padding(16)
        }
        .frame(minWidth: 380, idealWidth: 420, minHeight: 320, idealHeight: 440)
        .background(Theme.body)
        .tint(Theme.select)
        .navigationTitle("Connections")
        .background(WindowChrome(kind: .signOn, classic: Classic.shared.on))
        .sheet(isPresented: $adding) { AddConnectionSheet(store: store) }
        .task { await store.refresh() }
        .onDisappear { store.stop() }
    }
}

/// One connection: status dot, name, state, and the actions that apply.
private struct ConnectionRow: View {
    let server: MCPServer
    let store: ConnectionStore

    var body: some View {
        let busy = store.working.contains(server.name)
        let on = !store.disabled.contains(server.name)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(dot(on: on)).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(server.name).foregroundStyle(Theme.ink).lineLimit(1)
                Text(busy ? "Working…" : detail(on: on))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if on, !busy {
                    HStack(spacing: 10) {
                        if server.status == "needs-auth" {
                            Button("Sign In") { store.signIn(server.name) }
                        } else if server.canReconnect {
                            Button("Reconnect") { store.reconnect(server.name) }
                        }
                        if server.canRemove {
                            Button("Remove", role: .destructive) { store.remove(server.name) }
                        }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { on }, set: { store.setEnabled(server.name, $0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(busy)
                .help(on ? "Turn off for all chats" : "Turn on for all chats")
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
        if let note = server.origin { parts.append(note) }
        return parts.joined(separator: " · ")
    }
}

/// Adds a server for every chat: a name plus a web address or a command.
private struct AddConnectionSheet: View {
    let store: ConnectionStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var target = ""
    @State private var problem: String?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Connection").font(.headline)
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
                    saving = true
                    Task {
                        problem = await store.add(name: name, target: target)
                        saving = false
                        if problem == nil { dismiss() }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(saving || name.isEmpty || target.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(18)
        .frame(width: 360)
    }
}
