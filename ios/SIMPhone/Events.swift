import Foundation
import SIMCore

/// Anonymous diagnostics: what the app did and what went wrong, never what was said.
/// Off in demo mode, and when `EventLog.enabledKey` is set to false.
enum Events {
    private static let log: EventLog? = UserDefaults.standard.bool(forKey: "demo") ? nil
        : EventLog.standard(app: "SIM iPhone", defaults: .standard,
                            folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])

    static func record(_ name: String, _ props: [String: String] = [:]) {
        log?.record(name, props)
    }
}
