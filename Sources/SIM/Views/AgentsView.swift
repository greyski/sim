import SwiftUI
import SIMCore

/// The Agents window: each agent subscription SIM chats through, connected or not.
/// SIM has no account of its own, so this replaces signing on and off.
struct AgentsView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ActionIcon(name: "identification_card", fallback: "person.text.rectangle", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Agents").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("The accounts your chats run on.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Backends.all, id: \.id) { AgentRow(backend: $0) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.body)
        }
        .frame(width: 380)
        .frame(minHeight: 240)
        .navigationTitle("Agents")
        .simWindow(.utility, filled: false)
        .onChange(of: Backends.all.map { $0.auth.state }) { old, new in
            // Just connected: carry on in the Buddy List once nothing is left to connect.
            guard zip(old, new).contains(where: { $0 == .signingIn && $1 == .signedIn }) else { return }
            openWindow(id: "buddies")
            if !new.contains(.signedOut) { dismissWindow(id: "agents") }
        }
    }
}

/// One agent: who it's signed in as, or a form to connect it.
private struct AgentRow: View {
    let backend: any AgentBackend
    @State private var connecting = false
    @State private var confirmDisconnect = false
    @State private var email = ""
    @State private var plan: String?

    var body: some View {
        let auth = backend.auth
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Silhouette(icon: backend.icon, color: Theme.ink, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(backend.name).font(.headline).foregroundStyle(Theme.ink)
                    Text(status(auth)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                switch auth.state {
                case .signedIn:
                    Button("Disconnect…") { confirmDisconnect = true }
                case .signingIn:
                    ProgressView().controlSize(.small)
                    Button("Cancel") { auth.cancelSignOn() }
                case .signedOut, .unknown:
                    if !connecting {
                        Button("Connect…") {
                            email = auth.savedAccount ?? ""
                            plan = auth.form.plans.first?.id
                            connecting = true
                        }
                        .disabled(auth.state == .unknown)
                    }
                }
            }
            if connecting && auth.state == .signedOut {
                form(auth)
            }
            if let msg = auth.message {
                Text(msg).font(.callout).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            }
            if auth.state == .signingIn, let url = auth.loginURL {
                Link("Browser didn't open? Click here.", destination: url).font(.callout)
            }
        }
        .padding(12)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .confirmationDialog("Disconnect \(backend.name)?", isPresented: $confirmDisconnect) {
            Button("Disconnect", role: .destructive) { auth.signOff() }
        } message: {
            Text("This signs \(backend.name)'s command-line tool out on this Mac too. Its chats stay saved and readable.")
        }
        .onChange(of: auth.state) { if auth.state != .signedOut { connecting = false } }
    }

    private func status(_ auth: any AgentAuth) -> String {
        switch auth.state {
        case .signedIn: auth.account.map { "Connected as \($0)" } ?? "Connected"
        case .signingIn: "Finish in your browser…"
        case .signedOut: "Not connected"
        case .unknown: "Checking…"
        }
    }

    private func form(_ auth: any AgentAuth) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if auth.form.asksEmail {
                TextField("Account email (optional)", text: $email)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.emailAddress)
                    .onSubmit { auth.signOn(email: email, plan: plan) }
            }
            if !auth.form.plans.isEmpty {
                Picker("Plan", selection: $plan) {
                    ForEach(auth.form.plans, id: \.id) { Text($0.label).tag(Optional($0.id)) }
                }
                .pickerStyle(.radioGroup)
                .font(.callout)
            }
            HStack {
                Spacer()
                Button("Cancel") { connecting = false }
                Button("Connect") { auth.signOn(email: email, plan: plan) }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}
