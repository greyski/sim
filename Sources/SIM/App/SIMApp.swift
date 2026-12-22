import AppKit
import SwiftUI

/// IM windows aren't scenes; `IMWindows` opens them directly so they're
/// never restored at launch.
@main
struct SIMApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Buddy List", id: "buddies") {
            BuddyListView()
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 270, height: 600)
        .commands { SIMCommands() }

        Window("Sign On", id: "signon") {
            SignOnView()
        }
        .windowResizability(.contentSize)

        Window("Connections", id: "connections") {
            ConnectionsView()
        }
        .windowResizability(.contentMinSize)

        Window("My Profile", id: "profile") {
            ProfileView()
        }
        .windowResizability(.contentSize)

        Window("Pair iPhone", id: "pair") {
            PairPhoneView()
        }
        .windowResizability(.contentSize)
    }
}

/// The menu bar uses the short app name; About credits the full name.
struct SIMCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.chat) private var focusedChat
    @AppStorage(Classic.key, store: Paths.defaults) private var classic = false
    @AppStorage(BuddyListUI.skipDeleteKey, store: Paths.defaults) private var skipDeleteConfirm = false
    @AppStorage(Models.defaultKey, store: Paths.defaults) private var defaultModel = ""
    @AppStorage(EventLog.enabledKey, store: Paths.defaults) private var shareDiagnostics = true
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About SIM") {
                NSApp.orderFrontStandardAboutPanel(options: [
                    .applicationName: "SIM",
                    .credits: NSAttributedString(
                        string: "Slop Instant Messenger",
                        attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium),
                                     .foregroundColor: NSColor.secondaryLabelColor]),
                ])
                NSApp.activate()
            }
        }
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { Updater.shared.checkNow() }
            Divider()
            // Only the recoverable Delete; Delete Permanently always asks.
            Toggle("Ask Before Moving to Trash", isOn: Binding(
                get: { !skipDeleteConfirm },
                set: { skipDeleteConfirm = !$0 }))
            Toggle("Share Diagnostics", isOn: Binding(
                get: { shareDiagnostics },
                set: { shareDiagnostics = $0; Events.setEnabled($0) }))
            // New chats start on this; chats with their own pick keep it.
            Picker("Model", selection: Binding(get: { defaultModel }, set: { Models.setDefault($0) })) {
                Text("Default").tag("")
                Divider()
                ForEach(AgentModel.all) { Text($0.label).tag($0.alias) }
            }
        }
        CommandGroup(after: .textEditing) {
            Button("Find in Chat…") { focusedChat?.find() }
            .keyboardShortcut("f")
            .disabled(focusedChat == nil)
        }
        CommandGroup(before: .toolbar) {
            Toggle("Classic Mode", isOn: Binding(
                get: { classic },
                set: { classic = $0; Classic.shared.on = $0 }))
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
        }
        CommandGroup(replacing: .newItem) {
            Button("New IM") { IMWindows.show(IMRef.fresh()) }
                .keyboardShortcut("n")
                .disabled(Backends.forNewChat == nil)
            Button("Buddy List") { openWindow(id: "buddies") }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            Button("Sign On…") { openWindow(id: "signon") }
            Button("Pair iPhone…") { openWindow(id: "pair") }
        }
    }
}

/// Window restoration is disabled in two places because macOS 14 has no
/// scene-level control. Tabbing is off because IM windows stop their chat on
/// disappear, which a background tab would trigger.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)   // a write to an exited CLI process should fail, not kill the app
        Events.record("app.launch", ["installed": String(Updater.shared.isInstalledCopy)])
        Updater.shared.start()
        DoneAlerts.shared.start()
        NSApp.setActivationPolicy(.regular)
        // Each time SIM comes forward, to trace focus changes.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { _ in
            // A click or key press in SIM means the person brought it forward.
            let event = NSApp.currentEvent.map { "\($0.type)" } ?? "none"
            let from = NSWorkspace.shared.menuBarOwningApplication?.localizedName ?? "unknown"
            Log.info("app: came forward (event: \(event), menu bar: \(from))")
        }
        if AppState.startsQuietly {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(10))
                AppState.shared.settling = false
            }
        } else {
            NSApp.activate()
        }
        Task { @MainActor in
            Auth.shared.check()
            SpinnerVerbs.loadInBackground()
            PhoneBridge.shared.start()
        }
    }
    /// Quitting stops every chat, so confirm while any is working.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reply = confirmQuit()
        if reply == .terminateNow { AppState.shared.quitting = true }
        return reply
    }

    @MainActor private func confirmQuit() -> NSApplication.TerminateReply {
        let working = AppState.shared.busy.count
        let helpers = AppState.shared.helpersRunning.values.reduce(0, +)
        guard working > 0 || helpers > 0 else { return .terminateNow }
        let alert = NSAlert()
        if working > 0 {
            alert.messageText = working == 1 ? "A buddy is still working in a chat."
                                             : "Buddies are still working in \(working) chats."
        } else {
            alert.messageText = helpers == 1 ? "A helper is still working."
                                             : "\(helpers) helpers are still working."
        }
        alert.informativeText = "Quitting SIM stops it. The conversation is saved, but the task in progress ends."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        Events.record("app.quit")
        SIMProcesses.stopAll()
        AgentCLI.terminateAll()
        Updater.shared.reopenIfUpdated()
    }

    func application(_ app: NSApplication, shouldSaveSecureApplicationState coder: NSCoder) -> Bool { false }
    func application(_ app: NSApplication, shouldRestoreSecureApplicationState coder: NSCoder) -> Bool { false }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
