import SwiftUI

/// The Sign On window: an optional account email, a plan choice
/// (subscription or Console), and the Sign On button, driving `Auth.shared`.
/// Shows sign-in progress and a fallback login link while signing in, and
/// swaps itself for the Buddy List once signed in.
struct SignOnView: View {
    private var auth = Auth.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var email = ""
    @State private var useConsole = false

    var body: some View {
        VStack(spacing: 0) {
            Banner(title: "SIM", subtitle: "Slop Instant Messenger", big: true)
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Account").font(.headline).foregroundStyle(Theme.ink)
                    TextField("you@example.com", text: $email)
                        .textFieldStyle(.roundedBorder)
                        .textContentType(.emailAddress)
                        .onSubmit(signOn)
                    Text("The email on your agent account. Optional.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker("Plan", selection: $useConsole) {
                    Text("Subscription").tag(false)
                    Text("API billing").tag(true)
                }
                .pickerStyle(.radioGroup)
                .font(.callout)

                if let msg = auth.message {
                    Text(msg).font(.callout).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if auth.state == .signingIn, let url = auth.loginURL {
                    Link("Browser didn't open? Click here.", destination: url).font(.callout)
                }

                Spacer(minLength: 0)
                HStack {
                    if auth.state == .signingIn {
                        ProgressView().controlSize(.small)
                        Button("Cancel") { auth.cancelSignOn() }
                    }
                    Spacer()
                    Button(action: signOn) {
                        VStack(spacing: 2) {
                            ActionIcon(name: "signon", fallback: "figure.walk", size: 52)
                            Text("Sign On").font(.callout.weight(.semibold))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.ink)
                    .keyboardShortcut(.defaultAction)
                    .help("Sign On (Return)")
                    .disabled(auth.state == .signingIn)
                }
            }
            .padding(18)
            .frame(maxHeight: .infinity)
            .background(Theme.body)
        }
        .frame(width: 320, height: 430)
        .tint(Theme.select)
        .navigationTitle("Sign On")
        .background(WindowChrome(kind: .signOn, classic: Classic.shared.on))
        .onAppear { email = auth.savedAccount ?? "" }
        .onChange(of: auth.state) {
            if auth.state == .signedIn {
                openWindow(id: "buddies")
                dismissWindow(id: "signon")
            }
        }
    }

    private func signOn() {
        auth.signOn(email: email, console: useConsole)
    }
}
