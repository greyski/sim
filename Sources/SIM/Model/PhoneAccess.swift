import AppKit
import Foundation

/// Whether open chats are reachable from the phone app via Remote Control.
///
/// The usual failure is the account's missing one-time OK, which a background
/// session can't ask for, so `setUp` opens Terminal to give it.
@MainActor
@Observable
final class PhoneAccess {
    static let shared = PhoneAccess()

    /// The first failure; nil once dismissed.
    var problem: String?
    /// The setup command for the agent that failed, if it has one.
    private(set) var setupCommand: String?
    @ObservationIgnored private var dismissed = false

    func report(_ why: String, agent: any AgentBackend) {
        Log.info("remote control (\(agent.name)): \(why)")
        guard !dismissed, problem == nil else { return }
        problem = why
        setupCommand = agent.remoteControlSetup
    }

    /// Hides the note until SIM is next opened.
    func dismiss() {
        dismissed = true
        problem = nil
    }

    func retry() {
        problem = nil
        for chat in Chat.running { chat.enableRemoteControl() }
    }

    func setUp() {
        guard let setupCommand else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SIM Phone Setup.command")
        let path = AgentCLI.environment["PATH"] ?? ""
        let script = """
        #!/bin/zsh
        export PATH=\(AgentCLI.quote([path]))
        clear
        echo "SIM: turning on remote chats for your phone."
        echo "Confirm when asked. Once it says it's ready, close this window and click Try Again in SIM."
        echo
        \(setupCommand)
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
