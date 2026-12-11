import AppKit
import Foundation

/// Whether SIM's chats reach the Claude app on the person's phone.
///
/// Every open chat turns on Remote Control for its session, under whatever
/// account the agent is signed into. When that fails (most often because the
/// account hasn't given Remote Control its one-time OK, which a background
/// session can't ask for), the first reason is kept here and the Buddy List
/// shows it once, with Set Up… to give that OK in Terminal and Try Again to
/// retry every open chat. Main-actor only.
@MainActor
@Observable
final class PhoneAccess {
    static let shared = PhoneAccess()

    /// Why chats aren't reaching the phone; nil while they are, or once dismissed.
    var problem: String?
    @ObservationIgnored private var dismissed = false

    /// Records a chat's failure to turn on Remote Control, unless dismissed.
    func report(_ why: String) {
        Log.info("remote control: \(why)")
        if !dismissed, problem == nil { problem = why }
    }

    /// Hides the note until SIM is next opened.
    func dismiss() {
        dismissed = true
        problem = nil
    }

    /// Retries Remote Control for every open chat; the note returns if one still fails.
    func retry() {
        problem = nil
        for chat in Chat.running { chat.enableRemoteControl() }
    }

    /// Opens Terminal on `claude remote-control`, which asks for the one-time OK.
    func setUp() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SIM Phone Setup.command")
        let path = AgentCLI.environment["PATH"] ?? ""
        let script = """
        #!/bin/zsh
        export PATH=\(AgentCLI.quote([path]))
        clear
        echo "SIM: turning on chats in the Claude app on your phone."
        echo "Confirm when asked. Once it says it's ready, close this window and click Try Again in SIM."
        echo
        claude remote-control
        """
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
        } catch {
            Log.info("phone setup: \(error.localizedDescription)")
        }
    }
}
