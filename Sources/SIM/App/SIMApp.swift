import AppKit
import SwiftUI

/// The app's entry point and scenes: a single Buddy List window (the
/// primary scene), a Sign On window and a Connections window. IM windows are not scenes; `IMWindows`
/// opens them directly, so they are never restored at launch.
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
    }
}

/// Menu-bar commands: About, the View > Classic Mode toggle (persisted via
/// `@AppStorage` and mirrored to `Classic.shared`), and File items for a new
/// IM, the Buddy List, and Sign On. The menu bar uses the short app name; the
/// About panel credits the full name.
struct SIMCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Classic.key) private var classic = false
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
            Button("Buddy List") { openWindow(id: "buddies") }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            Button("Sign On…") { openWindow(id: "signon") }
        }
    }
}

/// App lifecycle policy.
///
/// - No window restoration: the app always opens to the Buddy List alone and
///   chats reopen from there. Restoration is disabled through both the
///   `NSQuitAlwaysKeepsWindows` default and the secure-state delegate methods,
///   since macOS 14 lacks scene-level restoration controls. The Buddy List
///   keeps its position via frame autosave.
/// - Window tabbing is off: IM windows stop their chat on disappear, which a
///   background tab would also trigger.
/// - Quitting stops every chat, so it confirms first if any chat is busy.
/// - Closing the last window does not quit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        Task { @MainActor in Auth.shared.check()
        SpinnerVerbs.loadInBackground() }
    }
    /// Confirms before quitting while any chat is working.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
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
        AgentLink.stopAll()
    }

    func application(_ app: NSApplication, shouldSaveSecureApplicationState coder: NSCoder) -> Bool { false }
    func application(_ app: NSApplication, shouldRestoreSecureApplicationState coder: NSCoder) -> Bool { false }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }}
