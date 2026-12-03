import Foundation
import Observation

/// The agent CLI's sign-in state, driven entirely by the `claude auth`
/// subcommands (`status`, `login`, `logout`). Sign-in completes in the
/// browser; the login URL is scraped from the CLI's output so it can be
/// offered as a link if the browser doesn't open. The last signed-in email
/// is remembered in user defaults to prefill the next sign-on.
/// Main-actor only; process callbacks hop to the main actor.
@MainActor
@Observable
final class Auth {
    static let shared = Auth()

    enum State: Equatable { case unknown, signedIn, signedOut, signingIn }

    private(set) var state: State = .unknown
    /// Email of the signed-in account.
    private(set) var account: String?
    private(set) var plan: String?
    /// Status or error text for the sign-on window.
    private(set) var message: String?
    /// Login link, in case the browser didn't open.
    private(set) var loginURL: URL?

    @ObservationIgnored private var loginProcess: Process?
    /// Output of the running `claude auth login`.
    @ObservationIgnored private var loginOutput = ""

    var savedAccount: String? {
        get { UserDefaults.standard.string(forKey: "lastAccount") }
        set { UserDefaults.standard.set(newValue, forKey: "lastAccount") }
    }

    /// Refreshes `state`, account and plan from `claude auth status`.
    func check() {
        Task {
            let out = await Self.run(["auth", "status"])
            guard let data = out.output.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                self.state = .signedOut
                self.message = out.status == 127 ? "The agent command-line tool isn't installed." : nil
                return
            }
            if obj["loggedIn"] as? Bool == true {
                self.account = obj["email"] as? String
                self.plan = (obj["subscriptionType"] as? String).map { $0.capitalized }
                if let a = self.account { self.savedAccount = a }
                self.state = .signedIn
                self.message = nil
            } else {
                self.state = .signedOut
            }
        }
    }

    /// Runs `claude auth login`, which finishes in the browser.
    func signOn(email: String, console: Bool) {
        guard state != .signingIn else { return }
        state = .signingIn
        message = "Opening your browser to finish signing on…"
        loginURL = nil
        var args = ["auth", "login", console ? "--console" : "--claudeai"]
        let e = email.trimmingCharacters(in: .whitespaces)
        if !e.isEmpty { args += ["--email", e] }

        let p = Self.process(args)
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
            let status = proc.terminationStatus
            Task { @MainActor in
                guard let self else { return }
                self.loginProcess = nil
                Log.info("auth login exited \(status)")
                if status != 0 {
                    let last = self.loginOutput.split(separator: "\n").last.map(String.init) ?? ""
                    self.message = "Sign on didn't finish. \(last)"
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

    /// Confirms a suspected expired login and signs out if it is.
    func reportAuthError() {
        Task {
            let out = await Self.run(["auth", "status"])
            if out.output.contains("\"loggedIn\": false") || out.output.contains("\"loggedIn\":false") {
                self.state = .signedOut
                self.message = "Your sign-in ended. Sign on again to keep chatting."
            }
        }
    }

    // MARK: - Process helpers

    private static func process(_ args: [String]) -> Process {
        AgentCLI.process(AgentCLI.quote(args))
    }

    /// Runs `claude <args>` to completion; status 127 if it can't start.
    private static func run(_ args: [String]) async -> (status: Int32, output: String) {
        await withCheckedContinuation { cont in
            let p = process(args)
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            p.terminationHandler = { proc in
                let d = pipe.fileHandleForReading.readDataToEndOfFile()
                cont.resume(returning: (proc.terminationStatus, String(decoding: d, as: UTF8.self)))
            }
            do { try p.run() } catch { cont.resume(returning: (127, "")) }
        }
    }
}
