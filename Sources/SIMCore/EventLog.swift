import Foundation

/// Collects small diagnostic events and posts them in batches to an endpoint.
/// An event is a name and a few short facts; it carries no user content.
/// Unsent events are kept in `store` so they survive a quit and go out later.
/// Safe from any thread.
public final class EventLog: @unchecked Sendable {
    public struct Event: Codable, Equatable, Sendable {
        public let name: String
        /// ISO 8601, UTC.
        public let at: String
        public let props: [String: String]
    }

    /// Who is reporting: sent once with every batch.
    public struct Source: Sendable {
        /// A random id for this copy of the app, not tied to a person.
        public let install: String
        public let app: String
        public let version: String
        public let os: String

        public init(install: String, app: String, version: String, os: String) {
            self.install = install; self.app = app; self.version = version; self.os = os
        }
    }

    /// Posts a batch; true once the endpoint has it.
    public typealias Sender = @Sendable (URLRequest) async -> Bool

    public static let defaultEndpoint = URL(string: "https://events.kingween.com/e")!
    /// Most events kept while the endpoint can't be reached; the oldest go first.
    public static let capacity = 500
    /// Most events in one post.
    public static let batchSize = 100
    static let valueLimit = 200

    private let endpoint: URL
    private let source: Source
    private let store: URL?
    private let enabled: @Sendable () -> Bool
    private let send: Sender
    private let delay: Duration
    private let lock = NSLock()
    private var pending: [Event] = []
    private var flushing = false
    private var scheduled = false

    /// `enabled` is asked on every record and flush, so a setting takes effect at once.
    /// `delay` is how long a new event waits for others before a batch goes out.
    public init(endpoint: URL = EventLog.defaultEndpoint, source: Source, store: URL? = nil,
                delay: Duration = .seconds(5),
                enabled: @escaping @Sendable () -> Bool = { true },
                send: @escaping Sender = EventLog.post) {
        self.endpoint = endpoint
        self.source = source
        self.store = store
        self.delay = delay
        self.enabled = enabled
        self.send = send
        if let store, let d = try? Data(contentsOf: store),
           let saved = try? JSONDecoder().decode([Event].self, from: d) {
            pending = Array(saved.suffix(Self.capacity))
        }
        if !pending.isEmpty { schedule() }
    }

    /// Events not yet delivered.
    public var waiting: [Event] { lock.withLock { pending } }

    public func record(_ name: String, _ props: [String: String] = [:], at date: Date = .now) {
        guard enabled() else { return }
        let event = Event(name: name, at: Self.stamp(date), props: props.mapValues(Self.scrub))
        lock.withLock {
            pending.append(event)
            if pending.count > Self.capacity { pending.removeFirst(pending.count - Self.capacity) }
            save()
        }
        schedule()
    }

    /// Drops everything not yet sent, for when the setting is turned off.
    public func clear() {
        lock.withLock {
            pending = []
            save()
        }
    }

    /// Sends what's waiting, a batch at a time, and stops at the first failure;
    /// the rest goes out with the next flush.
    public func flush() async {
        guard enabled() else { return clear() }
        guard lock.withLock({ flushing ? false : { flushing = true; return true }() }) else { return }
        defer { lock.withLock { flushing = false } }
        while true {
            let batch = lock.withLock { Array(pending.prefix(Self.batchSize)) }
            guard !batch.isEmpty, let request = request(for: batch), await send(request) else { return }
            lock.withLock {
                pending.removeFirst(min(batch.count, pending.count))
                save()
            }
        }
    }

    private func schedule() {
        guard lock.withLock({ scheduled ? false : { scheduled = true; return true }() }) else { return }
        let delay = delay
        Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(for: delay)
            self?.lock.withLock { self?.scheduled = false }
            await self?.flush()
        }
    }

    func request(for batch: [Event]) -> URLRequest? {
        struct Body: Encodable {
            let install, app, version, os: String
            let events: [Event]
        }
        let body = Body(install: source.install, app: source.app, version: source.version, os: source.os, events: batch)
        guard let data = try? JSONEncoder().encode(body) else { return nil }
        var r = URLRequest(url: endpoint)
        r.httpMethod = "POST"
        r.httpBody = data
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.timeoutInterval = 15
        return r
    }

    /// Call with the lock held.
    private func save() {
        guard let store else { return }
        if pending.isEmpty {
            try? FileManager.default.removeItem(at: store)
        } else if let d = try? JSONEncoder().encode(pending) {
            try? d.write(to: store, options: .atomic)
        }
    }

    public static let post: Sender = { request in
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return false }
        // A batch the endpoint rejects as malformed would be rejected forever, so it counts as done.
        return (200..<300).contains(http.statusCode) || http.statusCode == 400 || http.statusCode == 413
    }

    /// Shortens a value and hides the home folder, which contains the account name.
    public static func scrub(_ value: String) -> String {
        let home = NSHomeDirectory()
        let s = home.count > 1 ? value.replacingOccurrences(of: home, with: "~") : value
        return String(s.prefix(valueLimit))
    }

    static func stamp(_ date: Date) -> String {
        date.formatted(.iso8601)
    }
}

extension EventLog {
    /// Preference for the off switch; on unless set to false.
    public static let enabledKey = "shareDiagnostics"
    /// Optional preference holding another endpoint, for a self-hosted one.
    public static let endpointKey = "eventsURL"
    /// Preference holding this copy's random id.
    public static let installKey = "installID"

    public static func isEnabled(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    /// The log an app uses: it names itself `app`, reads its settings and random
    /// install id from `defaults`, and keeps unsent events in `folder`.
    public static func standard(app: String, defaults: UserDefaults, folder: URL) -> EventLog {
        nonisolated(unsafe) let defaults = defaults
        let install = defaults.string(forKey: installKey) ?? {
            let id = UUID().uuidString.lowercased()
            defaults.set(id, forKey: installKey)
            return id
        }()
        let v = ProcessInfo.processInfo.operatingSystemVersion
        #if os(iOS)
        let system = "iOS"
        #else
        let system = "macOS"
        #endif
        let source = Source(
            install: install, app: app,
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            os: "\(system) \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")
        let endpoint = defaults.string(forKey: endpointKey).flatMap(URL.init(string:)) ?? defaultEndpoint
        return EventLog(endpoint: endpoint, source: source, store: folder.appendingPathComponent("events.json"),
                        enabled: { isEnabled(in: defaults) })
    }
}
