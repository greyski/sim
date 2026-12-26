import Foundation
import Observation

/// The agent CLI's sign-in state, driven by its `auth` subcommands.
@MainActor
@Observable
final class Auth: AgentAuth {
    static let shared = Auth()

    typealias State = AgentAuthState

    let form = SignOnForm(asksEmail: true, plans: [("subscription", "Subscription"), ("api", "API billing")])

    private(set) var state: State = .unknown
    /// The signed-in email.
    private(set) var account: String?
    /// Status or error text for the Agents window.
    private(set) var message: String?
    /// Scraped from the login output, in case the browser didn't open.
    private(set) var loginURL: URL?

    @ObservationIgnored private var loginProcess: Process?
    @ObservationIgnored private var loginOutput = ""

    var savedAccount: String? {
        get { Paths.defaults.string(forKey: "lastAccount") }
        set { Paths.defaults.set(newValue, forKey: "lastAccount") }
    }

    func check() {
        Task {
            let out = await Self.run(["auth", "status"])
            guard let obj = Self.jsonObject(in: out.output) else {
                self.state = .signedOut
                self.message = out.status == 127 ? "The `claude` command-line tool isn't installed, or SIM can't find it." : nil
                return
            }
            if obj["loggedIn"] as? Bool == true {
                self.account = obj["email"] as? String
                if let a = self.account { self.savedAccount = a }
                self.state = .signedIn
                self.message = nil
            } else {
                self.state = .signedOut
            }
        }
    }

    /// Sign-in finishes in the browser.
    func signOn(email: String, plan: String?) {
        let console = plan == "api"
        guard state != .signingIn else { return }
        state = .signingIn
        message = "Opening your browser to finish connecting…"
        loginURL = nil
        var args = ["auth", "login", console ? "--console" : "--claudeai"]
        let e = email.trimmingCharacters(in: .whitespaces)
        if !e.isEmpty { args += ["--email", e] }

        let p = AgentCLI.process(ClaudeBackend.command, AgentCLI.quote(args))
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        loginOutput = ""
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            let s = String(decoding: d, as: UTF8.self)
            Task { @MainActor in
                guard let self else { return }
                self.loginOutput += s
                if self.loginURL == nil,
                   let m = self.loginOutput.range(of: #"https://[^\s"']+"#, options: .regularExpression) {
                    self.loginURL = URL(string: String(self.loginOutput[m]))
                }
            }
        }
        p.terminationHandler = { [weak self] proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            let status = proc.terminationStatus, pid = proc.processIdentifier
            Task { @MainActor in
                // A cancelled sign-on must not reset a newer one.
                guard let self, self.loginProcess?.processIdentifier == pid else { return }
                self.loginProcess = nil
                Log.info("auth login exited \(status)")
                if status != 0 {
                    let last = self.loginOutput.split(separator: "\n").last.map(String.init) ?? ""
                    self.message = "Connecting didn't finish. \(last)"
                    self.state = .signedOut
                } else {
                    self.message = nil
                    self.check()
                }
            }
        }
        do {
            try p.run()
            loginProcess = p
        } catch {
            state = .signedOut
            message = "Couldn't start the agent: \(error.localizedDescription)"
        }
    }

    func cancelSignOn() {
        loginProcess?.terminate()
        loginProcess = nil
        state = .signedOut
        message = nil
    }

    func signOff() {
        Task {
            _ = await Self.run(["auth", "logout"])
            self.state = .signedOut
            self.message = nil
        }
    }

    /// Signs out only if `auth status` confirms the login expired.
    func reportAuthError() {
        Task {
            let out = await Self.run(["auth", "status"])
            if out.output.contains("\"loggedIn\": false") || out.output.contains("\"loggedIn\":false") {
                self.state = .signedOut
                self.message = "Your sign-in ended. Connect again to keep chatting."
            }
        }
    }

    /// The JSON object in `output`, skipping anything a shell profile printed around it.
    nonisolated static func jsonObject(in output: String) -> [String: Any]? {
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end,
              let data = String(output[start...end]).data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Status 127 if the CLI can't start, matching the shell's not-found code.
    private static func run(_ args: [String]) async -> (status: Int32, output: String) {
        let r = await AgentCLI.run(ClaudeBackend.command, AgentCLI.quote(args), timeout: 30)
        return (r.status, String(decoding: r.output, as: UTF8.self))
    }
}
