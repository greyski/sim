import Foundation
import SIMCore

/// Anonymous diagnostics: what SIM did and what went wrong, never what was said.
/// Off in a sandbox, and whenever the setting is turned off.
enum Events {
    /// Preference for the menu toggle; on unless set to false.
    nonisolated static let enabledKey = "shareDiagnostics"
    /// Optional preference holding another endpoint, for a self-hosted one.
    nonisolated static let endpointKey = "eventsURL"
    nonisolated static let installKey = "installID"

    nonisolated static var enabled: Bool {
        Paths.defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    nonisolated static func setEnabled(_ on: Bool) {
        Paths.defaults.set(on, forKey: enabledKey)
        if !on { log?.clear() }
    }

    private nonisolated static let log: EventLog? = {
        guard Paths.sandbox == nil else { return nil }
        let d = Paths.defaults
        let install = d.string(forKey: installKey) ?? {
            let id = UUID().uuidString.lowercased()
            d.set(id, forKey: installKey)
            return id
        }()
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let source = EventLog.Source(
            install: install, app: "SIM Mac",
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            os: "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")
        let endpoint = d.string(forKey: endpointKey).flatMap(URL.init(string:)) ?? EventLog.defaultEndpoint
        return EventLog(endpoint: endpoint, source: source,
                        store: Paths.appSupport.appendingPathComponent("events.json"),
                        enabled: { Events.enabled })
    }()

    nonisolated static func record(_ name: String, _ props: [String: String] = [:]) {
        log?.record(name, props)
    }
}
