import AppKit
import Foundation
import Network
import Observation

/// Serves the buddy list and chats to paired phones on the local network.
///
/// Listens over Bonjour once a pairing exists. A phone opening a chat opens its
/// window here too, so each chat still has exactly one agent.
@MainActor
@Observable
final class PhoneBridge {
    static let shared = PhoneBridge()

    private(set) var pairing: Pairing?
    /// Phones connected right now.
    private(set) var connected = 0
    /// Why listening failed, if it did.
    private(set) var problem: String?

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var phones: [ObjectIdentifier: Phone] = [:]
    @ObservationIgnored private var watched: Set<String> = []
    @ObservationIgnored private var buddiesQueued = false
    @ObservationIgnored private var watchingBuddies = false

    private static let url = Paths.appSupport.appendingPathComponent("phone-pairing.json")

    private init() {
        if let d = try? Data(contentsOf: Self.url) { pairing = try? JSONDecoder().decode(Pairing.self, from: d) }
    }

    /// Starts listening if a phone has been paired.
    func start() {
        guard Paths.sandbox == nil, pairing != nil, listener == nil else { return }
        listen()
        watchBuddies()
    }

    /// The pairing to show as a QR code, made on first use.
    func pairingForDisplay() -> Pairing {
        if let pairing { return pairing }
        let p = Pairing.fresh(service: Host.current().localizedName ?? "Mac")
        save(p)
        start()
        return p
    }

    /// Makes a new key, so phones paired before can no longer connect.
    func forgetPhones() {
        for p in phones.values { p.channel.cancel() }
        phones = [:]
        connected = 0
        listener?.cancel()
        listener = nil
        save(Pairing.fresh(service: Host.current().localizedName ?? "Mac"))
        start()
    }

    private func save(_ p: Pairing) {
        pairing = p
        guard let d = try? JSONEncoder().encode(p) else { return }
        try? d.write(to: Self.url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.url.path)
    }

    private func listen() {
        guard let pairing else { return }
        do {
            let l = try NWListener(using: pairing.parameters())
            l.service = NWListener.Service(name: pairing.service, type: Pairing.serviceType)
            l.stateUpdateHandler = { [weak self] s in
                MainActor.assumeIsolated {
                    switch s {
                    case .failed(let e):
                        Log.info("phone bridge: \(e)")
                        self?.problem = "Couldn't listen for phones: \(e.localizedDescription)"
                        self?.listener?.cancel()
                        self?.listener = nil
                    case .ready:
                        self?.problem = nil
                    default: break
                    }
                }
            }
            l.newConnectionHandler = { [weak self] c in
                MainActor.assumeIsolated { self?.accept(c) }
            }
            l.start(queue: .main)
            listener = l
            Log.info("phone bridge: listening as \(pairing.service)")
        } catch {
            problem = "Couldn't listen for phones: \(error.localizedDescription)"
        }
    }

    private func accept(_ c: NWConnection) {
        let phone = Phone(channel: WireChannel(c))
        let id = ObjectIdentifier(phone)
        phones[id] = phone
        phone.channel.onState = { [weak self] s in
            switch s {
            case .ready:
                Log.info("phone bridge: phone connected")
                self?.recount()
            case .failed, .cancelled:
                self?.phones[id] = nil
                self?.recount()
            default: break
            }
        }
        phone.channel.onMessage = { [weak self, weak phone] d in
            guard let phone, let a = try? JSONDecoder().decode(Wire.Action.self, from: d) else { return }
            self?.handle(a, from: phone)
        }
        phone.channel.start()
    }

    private func recount() {
        connected = phones.values.filter { $0.channel.connection.state == .ready }.count
    }

    private func handle(_ a: Wire.Action, from phone: Phone) {
        switch a {
        case .hello(let device):
            Log.info("phone bridge: hello from \(device)")
            phone.channel.send(Wire.Update.profile(profile))
            phone.channel.send(Wire.Update.buddies(buddies))
        case .open(let chat):
            // A phone that missed a deletion would otherwise reopen the chat here.
            guard AppState.shared.buddy(chat) != nil || Chat.live(chat) != nil else {
                phone.channel.send(Wire.Update.buddies(buddies))
                return
            }
            phone.open.insert(chat)
            phone.sent[chat] = nil
            phone.status[chat] = nil
            Task { await open(chat) }
        case .close(let chat):
            phone.open.remove(chat)
        case .send(let chat, let text):
            Task { await self.chat(chat)?.send(text) }
        case .stop(let chat):
            Chat.live(chat)?.stop()
        case .newChat:
            Log.info("phone bridge: new chats from the phone aren't supported yet")
        }
    }

    // MARK: Buddies

    private var profile: Wire.Profile {
        let b = BuddyIconBook.shared
        return Wire.Profile(name: ChatLine.myName, icon: b.mine, wallMotif: b.wallMotif, wallColor: b.wallColor)
    }

    private var buddies: [Wire.Buddy] {
        let s = AppState.shared
        return s.groups.groups.flatMap { g in
            (s.members[g] ?? []).map { b in
                Wire.Buddy(id: b.id, screenName: ScreenNames.name(for: b.id) ?? Chat.defaultScreenName, title: b.title,
                           group: g, online: s.isOnline(b.id), busy: s.busy.contains(b.id),
                           tint: Tints.tint(for: b.id).name, icon: BuddyIcons.icon(for: b.id),
                           wall: BuddyIcons.wall(for: b.id), lastActive: b.modified)
            }
        }
    }

    /// Sends the buddy list to every phone whenever it changes.
    private func watchBuddies() {
        guard !watchingBuddies else { return }
        watchingBuddies = true
        observe { [weak self] in _ = self?.buddies; _ = self?.profile } changed: { [weak self] in
            guard let self, !self.buddiesQueued else { return }
            self.buddiesQueued = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                self.buddiesQueued = false
                let p = self.profile, b = self.buddies
                for phone in self.phones.values {
                    phone.channel.send(Wire.Update.profile(p))
                    phone.channel.send(Wire.Update.buddies(b))
                }
            }
        }
    }

    // MARK: Chats

    /// The chat's live model, opening its window if needed.
    private func chat(_ id: String) async -> Chat? {
        if let c = Chat.live(id) { return c }
        IMWindows.show(IMRef(key: id))
        for _ in 0..<50 {
            if let c = Chat.live(id) { return c }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    private func open(_ id: String) async {
        guard let c = await chat(id) else { return }
        push(c, id)
        guard !watched.contains(id) else { return }
        watched.insert(id)
        observe { _ = c.lines; _ = c.typing; _ = c.verb; _ = c.helpers } changed: { [weak self, weak c] in
            guard let self, let c else { return }
            Task { @MainActor in self.push(c, id) }
        }
    }

    /// Sends each phone with the chat open what changed since it last heard.
    private func push(_ c: Chat, _ id: String) {
        let lines = c.lines.map(Self.wire)
        let status = Wire.Status(busy: c.typing, verb: c.verb.lowercased(), background: c.helpers)
        for phone in phones.values where phone.open.contains(id) {
            if let old = phone.sent[id] {
                let same = zip(old, lines).prefix { $0.id == $1.id }.count
                if same < lines.count || old.count != lines.count {
                    phone.channel.send(Wire.Update.tail(chat: id, from: same, lines: Array(lines[same...])))
                }
            } else {
                phone.channel.send(Wire.Update.transcript(chat: id, lines: lines))
            }
            phone.sent[id] = lines
            if phone.status[id] != status {
                phone.channel.send(Wire.Update.status(chat: id, status))
                phone.status[id] = status
            }
        }
    }

    private static func wire(_ l: ChatLine) -> Wire.Line {
        let kind: Wire.Line.Kind = switch l.kind {
        case .me: .me
        case .agent: .agent
        case .system: .system
        case .step: .step
        case .error: .error
        }
        return Wire.Line(id: l.id.uuidString, kind: kind, text: l.kind == .me ? MessageHTML.plain(l.text) : l.text)
    }

    /// Calls `changed` after anything `read` touches changes, for as long as `read` runs.
    private func observe(_ read: @escaping @MainActor () -> Void, changed: @escaping @MainActor () -> Void) {
        withObservationTracking { read() } onChange: {
            Task { @MainActor [weak self] in
                changed()
                self?.observe(read, changed: changed)
            }
        }
    }
}

/// One connected phone and what it has been sent.
@MainActor
private final class Phone {
    let channel: WireChannel
    var open: Set<String> = []
    var sent: [String: [Wire.Line]] = [:]
    var status: [String: Wire.Status] = [:]

    init(channel: WireChannel) { self.channel = channel }
}
