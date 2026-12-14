import Foundation
import SIMCore

/// Anonymous diagnostics: what SIM did and what went wrong, never what was said.
/// Off in a sandbox, and whenever the setting is turned off.
enum Events {
    nonisolated static func setEnabled(_ on: Bool) {
        Paths.defaults.set(on, forKey: EventLog.enabledKey)
        if !on { log?.clear() }
    }

    private nonisolated static let log: EventLog? = Paths.sandbox == nil
        ? EventLog.standard(app: "SIM Mac", defaults: Paths.defaults, folder: Paths.appSupport) : nil

    nonisolated static func record(_ name: String, _ props: [String: String] = [:]) {
        log?.record(name, props)
    }
}
