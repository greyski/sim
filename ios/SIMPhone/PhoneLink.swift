import Foundation
import Network
import Observation
import os
import SIMCore
import UIKit

/// The phone's view of the Mac: who's signed on, the buddies, and each chat's
/// lines and status, kept in sync over the paired connection.
/// Launch with `-demo YES` for sample data instead.
@MainActor
@Observable
final class PhoneLink {
    static let shared = PhoneLink()

    private(set) var pairing: Pairing? = PairingStore.load()
    private(set) var signedOn = false
    private(set) var connecting = false
    /// Why the last sign on failed or the connection dropped.
    private(set) var problem: String?
    private(set) var profile = Wire.Profile(name: "Me", icon: "sunglasses", wallMotif: "sparkles", wallColor: "sky")
    private(set) var buddies: [Wire.Buddy] = []
    private(set) var lines: [String: [Wire.Line]] = [:]
    private(set) var status: [String: Wire.Status] = [:]

    @ObservationIgnored private var channel: WireChannel?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var wantsOn = false
    @ObservationIgnored private var openChats: Set<String> = []
    /// Counts buddy list updates, so a refresh can tell when a fresh one lands.
    @ObservationIgnored private var buddyUpdates = 0
    let demo = UserDefaults.standard.bool(forKey: "demo")

    var macName: String? { pairing?.service }

    /// Handles a scanned pairing link, then signs on.
    func pair(with url: URL) -> Bool {
        guard let p = Pairing(url: url) else { return false }
        disconnect()
        PairingStore.save(p)
        pairing = p
        problem = nil
        signOn()
        return true
    }

    func signOn() {
        problem = nil
        wantsOn = true
        if demo {
            apply(.buddies(Sample.buddies))
            return
        }
        connect()
    }

    func signOff() {
        wantsOn = false
        disconnect()
        signedOn = false
        buddies = []
        lines = [:]
        status = [:]
        openChats = []
    }

    /// Forgets the Mac: signs off and deletes the pairing.
    func unpair() {
        signOff()
        PairingStore.clear()
        pairing = nil
        problem = nil
    }

    /// Coming back to the foreground: reconnects if the link dropped, otherwise
    /// asks the Mac for the latest buddy list.
    func resume() {
        guard wantsOn, !demo else { return }
        if channel == nil { connect() } else if !connecting { sayHello() }
    }

    /// Pull to refresh: like `resume()`, but returns once a fresh buddy list
    /// arrives, the connection fails, or it gives up waiting.
    func refresh() async {
        if demo {
            try? await Task.sleep(for: .milliseconds(500))
            return
        }
        guard wantsOn, pairing != nil else { return }
        let before = buddyUpdates
        let reconnecting = channel == nil
        if reconnecting { problem = nil }
        resume()
        let deadline = ContinuousClock.now + .seconds(reconnecting ? 12 : 5)
        while buddyUpdates == before, channel != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func open(_ chat: String) {
        openChats.insert(chat)
        if demo {
            if lines[chat] == nil { apply(.transcript(chat: chat, lines: Sample.transcript(for: chat))) }
            return
        }
        channel?.send(Wire.Action.open(chat: chat))
    }

    func close(_ chat: String) {
        openChats.remove(chat)
        channel?.send(Wire.Action.close(chat: chat))
    }

    func send(_ text: String, to chat: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if demo {
            let n = lines[chat]?.count ?? 0
            apply(.tail(chat: chat, from: n, lines: [Wire.Line(id: UUID().uuidString, kind: .me, text: t)]))
            Sample.reply(to: t, in: chat, link: self)
            return
        }
        channel?.send(Wire.Action.send(chat: chat, text: t))
    }

    func stop(_ chat: String) {
        if demo {
            Sample.cancel(chat)
            apply(.status(chat: chat, Wire.Status(busy: false, verb: "", background: [])))
            return
        }
        channel?.send(Wire.Action.stop(chat: chat))
    }

    func buddy(_ id: String) -> Wire.Buddy? { buddies.first { $0.id == id } }

    /// Groups in first-seen order, each with its buddies.
    var groups: [(name: String, buddies: [Wire.Buddy])] {
        var order: [String] = []
        for b in buddies where !order.contains(b.group) { order.append(b.group) }
        return order.map { g in (g, buddies.filter { $0.group == g }) }
    }

    func apply(_ u: Wire.Update) {
        switch u {
        case .profile(let p): profile = p
        case .buddies(let b):
            buddies = b
            buddyUpdates += 1
            // Forget chats deleted on the Mac.
            let ids = Set(b.map(\.id))
            openChats.formIntersection(ids)
            lines = lines.filter { ids.contains($0.key) }
            status = status.filter { ids.contains($0.key) }
            if wantsOn { signedOn = true }
        case .transcript(let chat, let l): lines[chat] = l
        case .tail(let chat, let from, let l):
            lines[chat] = Array((lines[chat] ?? []).prefix(from)) + l
        case .status(let chat, let s):
            status[chat] = s
            if let i = buddies.firstIndex(where: { $0.id == chat }) { buddies[i].busy = s.busy }
        }
    }

    // MARK: Connection

    /// Tries for about a minute before giving up. The first try can fail while
    /// iOS asks for local network access, so later tries pick up the answer.
    private func connect(attempt: Int = 0) {
        guard let pairing, channel == nil else { return }
        connecting = true
        let endpoint = NWEndpoint.service(name: pairing.service, type: Pairing.serviceType, domain: "local.", interface: nil)
        let c = WireChannel(NWConnection(to: endpoint, using: pairing.parameters()))
        channel = c
        c.onState = { [weak self, weak c] s in
            guard let self, let c, c === self.channel else { return }
            switch s {
            case .ready:
                self.connecting = false
                self.problem = nil
                self.timeout?.cancel()
                self.sayHello()
                for chat in self.openChats { c.send(Wire.Action.open(chat: chat)) }
            case .failed(let e):
                if self.connecting, attempt < 5 { self.retry(attempt) } else {
                    self.dropped("Lost SIM on \(pairing.service). (\(e.localizedDescription))")
                }
            case .cancelled:
                self.dropped(nil)
            case .waiting(let e):
                // Usually the Mac isn't reachable yet; keep trying until the timeout.
                if case .tls = e { self.dropped("\(pairing.service) didn't accept this phone. Pair again from SIM on your Mac.") }
            default: break
            }
        }
        c.onMessage = { [weak self] d in
            guard let u = try? JSONDecoder().decode(Wire.Update.self, from: d) else { return }
            self?.apply(u)
        }
        c.start()
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, !Task.isCancelled, self.connecting else { return }
            if attempt < 5 { self.retry(attempt) } else {
                self.dropped("Couldn't reach SIM on \(pairing.service). Make sure it's open and on the same Wi-Fi.")
            }
        }
    }

    private func retry(_ attempt: Int) {
        disconnect()
        connecting = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.wantsOn, self.channel == nil else { return }
            self.connect(attempt: attempt + 1)
        }
    }

    /// The Mac answers with the profile and buddy list.
    private func sayHello() {
        channel?.send(Wire.Action.hello(device: UIDevice.current.name))
    }

    private func dropped(_ why: String?) {
        let wasOn = signedOn
        disconnect()
        if let why { problem = why }
        // Stay on the buddy list through a drop; coming back to the app reconnects.
        if !wasOn { wantsOn = false }
    }

    private func disconnect() {
        timeout?.cancel()
        connecting = false
        let c = channel
        channel = nil
        c?.cancel()
    }
}

/// The pairing, kept in the Keychain.
enum PairingStore {
    private static var query: [String: Any] { [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.greyski.sim.phone",
        kSecAttrAccount as String: "pairing",
    ] }

    static func load() -> Pairing? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(Pairing.self, from: d)
    }

    static func save(_ p: Pairing) {
        guard let d = try? JSONEncoder().encode(p) else { return }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        if status != errSecSuccess {
            Logger().error("pairing not saved: \(status)")
        }
    }

    static func clear() {
        SecItemDelete(query as CFDictionary)
    }
}

/// Sample buddies and replies, for screenshots and trying the app without a Mac.
@MainActor
enum Sample {
    static let buddies: [Wire.Buddy] = {
        let now = Date()
        func b(_ id: String, _ name: String, _ title: String, _ group: String, _ tint: String, _ wall: String,
               online: Bool = true, ago: Double) -> Wire.Buddy {
            Wire.Buddy(id: id, screenName: name, title: title, group: group, online: online, busy: false,
                       tint: tint, icon: wall, wall: wall, lastActive: now - ago)
        }
        return [
            b("s1", "ScriptGoblin", "Fix the flaky upload test", "Buddies", "forest", "jack_o_lantern", ago: 60),
            b("s2", "ChatWizard_Ghost", "Plan the spring garden", "Buddies", "plum", "ghost", ago: 600),
            b("s3", "TruckHaggler99", "Compare dealer quotes", "Buddies", "rust", "pickup_truck", ago: 3600),
            b("s4", "PixelPal", "Sprite cleanup", "Side Projects", "indigo", "artist_palette", ago: 86_400),
            b("s5", "OldNotes", "Recipe ideas", "Offline", "olive", "cooking", online: false, ago: 600_000),
        ]
    }()

    static func transcript(for chat: String) -> [Wire.Line] {
        [
            Wire.Line(id: "\(chat)-1", kind: .me, text: "hey, where did we leave off?"),
            Wire.Line(id: "\(chat)-2", kind: .agent, text: "We'd narrowed it down to two options. I wrote both up in the notes file."),
            Wire.Line(id: "\(chat)-3", kind: .agent, text: "Want me to keep going with the first one?"),
        ]
    }

    private static var pending: [String: Task<Void, Never>] = [:]

    static func reply(to text: String, in chat: String, link: PhoneLink) {
        pending[chat]?.cancel()
        pending[chat] = Task { @MainActor in
            link.apply(.status(chat: chat, Wire.Status(busy: true, verb: "pondering", background: [])))
            for s in ["Reading notes.md", "Checking the latest changes"] {
                try? await Task.sleep(for: .milliseconds(900))
                if Task.isCancelled { return }
                let n = link.lines[chat]?.count ?? 0
                link.apply(.tail(chat: chat, from: n, lines: [Wire.Line(id: UUID().uuidString, kind: .step, text: s)]))
            }
            try? await Task.sleep(for: .milliseconds(900))
            if Task.isCancelled { return }
            // A real reply clears the step lines above it.
            let kept = (link.lines[chat] ?? []).filter { $0.kind != .step }
            link.apply(.transcript(chat: chat, lines: kept + [
                Wire.Line(id: UUID().uuidString, kind: .agent, text: "On it. Here's where things stand after \"\(text)\"."),
            ]))
            link.apply(.status(chat: chat, Wire.Status(busy: false, verb: "", background: [])))
        }
    }

    static func cancel(_ chat: String) {
        pending[chat]?.cancel()
        pending[chat] = nil
        let link = PhoneLink.shared
        link.apply(.transcript(chat: chat, lines: (link.lines[chat] ?? []).filter { $0.kind != .step }))
    }
}
