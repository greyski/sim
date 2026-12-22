import SwiftUI

/// App settings: the model new chats start on, done alerts, and a few preferences.
struct SettingsView: View {
    @AppStorage(Models.defaultKey, store: Paths.defaults) private var defaultModel = ""
    @AppStorage(DoneAlerts.macKey, store: Paths.defaults) private var alertOnMac = true
    @AppStorage(DoneAlerts.phoneKey, store: Paths.defaults) private var alertOnPhone = true
    @AppStorage(BuddyListUI.skipDeleteKey, store: Paths.defaults) private var skipDeleteConfirm = false
    @AppStorage(EventLog.enabledKey, store: Paths.defaults) private var shareDiagnostics = true
    private var bridge = PhoneBridge.shared

    var body: some View {
        VStack(spacing: 0) {
            Banner(title: "Settings")
            Form {
                Section {
                    Picker("Default Model", selection: Binding(get: { defaultModel }, set: { Models.setDefault($0) })) {
                        Text(Models.fallback.map { "Use Default (\(Models.label($0)))" } ?? "Use Default").tag("")
                        Divider()
                        ForEach(AgentModel.all) { Text($0.label).tag($0.alias) }
                    }
                } footer: {
                    Text("New chats start on this. Chats with their own pick keep it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("When a Buddy Is Done") {
                    Toggle("Show a notification on this Mac", isOn: $alertOnMac)
                    Toggle("Send a notification to your iPhone", isOn: $alertOnPhone)
                        .disabled(bridge.pairing == nil)
                        .help(bridge.pairing == nil ? "Pair an iPhone first." : "")
                }
                Section {
                    Toggle("Ask before moving chats to the Trash", isOn: Binding(
                        get: { !skipDeleteConfirm }, set: { skipDeleteConfirm = !$0 }))
                    Toggle("Share diagnostics", isOn: Binding(
                        get: { shareDiagnostics }, set: { shareDiagnostics = $0; Events.setEnabled($0) }))
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
        }
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .simWindow(.utility, filled: false)
    }
}
