import AppKit
import Foundation
import Network
import Observation

/// Serves the buddy list and chats to paired phones, on the local network and
/// through the relay when away.
///
/// Listens over Bonjour and joins the relay once a pairing exists. A phone
/// opening a chat opens its window here too, so each chat still has exactly one agent.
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
    @ObservationIgnored private var relay: RelayChannel? { didSet { relayPushes = false } }
    /// The relay said it can send pushes; older ones close on any text.
    @ObservationIgnored private var relayPushes = false
    @ObservationIgnored private var phones: [ObjectIdentifier: Phone] = [:]
    @ObservationIgnored private var watched: Set<String> = []
    @ObservationIgnored private var buddiesQueued = false
    @ObservationIgnored private var watchingBuddies = false

    private static let url = Paths.appSupport.appendingPathComponent("phone-pairing.json")
    /// A relay to use instead of the default, set in Pair Phone.
    static let relayKey = "relayURL"

    private init() {
        if let d = try? Data(contentsOf: Self.url) { pairing = try? JSONDecoder().decode(Pairing.self, from: d) }
        pairing?.relay = Self.relayOverride
    }

    /// Starts listening if a phone has been paired.
    func start() {
        guard Paths.sandbox == nil, pairing != nil else { return }
        if listener == nil { listen() }
        if relay == nil { joinRelay() }
        watchBuddies()
    }

    /// The pairing to show as a QR code, made on first use.
    func pairingForDisplay() -> Pairing {
        if let pairing { return pairing }
        let p = Self.freshPairing()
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
        relay = nil
        Push.save(nil)
        save(Self.freshPairing())
        start()
    }

    // MARK: Relay

    private static var relayOverride: URL? {
        Paths.defaults.string(forKey: relayKey).flatMap(Pairing.relayURL)
    }

    private static func freshPairing() -> Pairing {
        var p = Pairing.fresh(service: Host.current().localizedName ?? "Mac")
        p.relay = relayOverride
        return p
    }

    /// The relay as typed in Pair Phone; empty means the default.
    var relayText: String { pairing?.relay?.absoluteString ?? "" }

    /// Uses a different relay, or the default for empty text. Phones pick it up
    /// from the new QR code. Returns false if the text isn't a ws:// or wss:// URL.
    func setRelay(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let url = Pairing.relayURL(trimmed)
        guard trimmed.isEmpty || url != nil else { return false }
        Paths.defaults.set(url?.absoluteString, forKey: Self.relayKey)
        guard var p = pairing, p.relay != url else { return true }
        p.relay = url
        save(p)
        relay?.cancel()
        relay = nil
        start()
        return true
    }

    /// Joins the pairing's relay room as the mac, so phones away from home can
    /// reach it. The relay peer is served like any other phone.
    private func joinRelay() {
        guard let pairing else { return }
        let url = pairing.relayURL
        let r = RelayChannel(url: url, role: .mac, keys: pairing.relayKeys)
        relay = r
        r.onNote = { [weak self] in self?.relayNote($0) }
        attach(Phone(channel: r))
        Log.info("phone bridge: joining relay at \(url.host ?? url.absoluteString)")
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
        attach(Phone(channel: WireChannel(c)))
    }

    private func attach(_ phone: Phone) {
        let id = ObjectIdentifier(phone)
        phones[id] = phone
        let via = phone.channel is RelayChannel ? " via relay" : ""
        phone.channel.onState = { [weak self, weak phone] s in
            switch s {
            case .ready:
                Log.info("phone bridge: phone connected\(via)")
                Events.record("phone.connected", ["via": via.isEmpty ? "local" : "relay"])
                self?.recount()
            case .failed, .cancelled:
                if self?.phones[id] != nil { Events.record("phone.disconnected", ["via": via.isEmpty ? "local" : "relay"]) }
                if case .failed(let why) = s, !via.isEmpty {
                    Log.info("phone bridge: relay stopped: \(why)")
                    Events.record("relay.stopped", ["reason": why])
                }
                self?.phones[id] = nil
                // A dead relay is joined again on the next start.
                if let self, self.relay === phone?.channel { self.relay = nil }
                self?.recount()
            default:
                // The relay's phone left; whoever comes next says hello and reopens its chats.
                phone?.forget()
                self?.recount()
            }
        }
        phone.channel.onMessage = { [weak self, weak phone] d in
            guard let phone, let a = try? JSONDecoder().decode(Wire.Action.self, from: d) else { return }
            self?.handle(a, from: phone)
        }
        phone.channel.start()
    }

    private func recount() {
        connected = phones.values.filter { $0.channel.isReady }.count
    }

    private func handle(_ a: Wire.Action, from phone: Phone) {
        switch a {
        case .hello(let device, let version):
            Log.info("phone bridge: hello from \(device)")
            phone.channel.send(Wire.Update.version(Wire.version))
            if let problem = Wire.versionProblem(mac: Wire.version, phone: version ?? 0) {
                Log.info("phone bridge: \(device) speaks version \(version ?? 0): \(problem)")
                return
            }
            phone.channel.send(Wire.Update.features([Wire.Feature.attachments, Wire.Feature.manage, Wire.Feature.push, Wire.Feature.ping]))
            phone.channel.send(Wire.Update.settings(settings))
            phone.channel.send(Wire.Update.profile(profile))
            phone.channel.send(Wire.Update.buddies(buddies))
            for (agent, limits) in Usage.shared.byAgent {
                phone.channel.send(Wire.Update.agentUsage(agent: agent.id.rawValue, limits: limits))
                // Older phones show one bar: the new-chat agent's.
                if agent.id == Self.settingsAgent.id { phone.channel.send(Wire.Update.usage(limits)) }
            }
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
            deliver(text, shown: nil, files: [], to: chat, from: phone)
        case .message(let chat, let text, let shown, let files):
            deliver(text, shown: shown, files: files, to: chat, from: phone)
        case .stop(let chat):
            Chat.live(chat)?.stop()
        case .setModel(let chat, let alias):
            let agent = AppState.shared.buddy(chat).map { Backends.get($0.backend) }
            guard alias.map({ a in agent?.models.contains { $0.alias == a } ?? false }) ?? true else { return }
            if let c = Chat.live(chat) { c.setModel(alias) } else { Models.keep(alias, for: chat) }
            queueBuddies()
        case .rename(let chat, let name):
            if !ScreenNames.rename(chat, to: name) { Log.info("phone bridge: \(name) isn't a valid screen name") }
            queueBuddies()
        case .move(let chat, let group):
            AppState.shared.move(chat, to: group)
            queueBuddies()
        case .acceptSplit(let chat, let line):
            Task {
                guard let c = await self.chat(chat),
                      let l = c.lines.first(where: { $0.id.uuidString == line }), let offer = l.split else { return }
                TopicSplit.accept(offer, line: l, in: c)
                self.queueBuddies()
            }
        case .newChat(let request, let text, let shown, let files, let group, let agent):
            startChat(request: request, text: text, shown: shown, files: files, group: group,
                      agent: agent.map(BackendID.init(rawValue:)), for: phone)
        case .delete(let chat, let summarize, let permanently):
            guard let b = AppState.shared.buddy(chat) else { return queueBuddies() }
            Task {
                let problem = summarize ? await AppState.shared.deleteWithSummary(b)
                    : AppState.shared.delete(b, permanently: permanently)
                notify(problem, done: true)
                queueBuddies()
            }
        case .merge(let keep, let others):
            let s = AppState.shared
            guard let k = s.buddy(keep) else { return queueBuddies() }
            let rest = others.compactMap(s.buddy)
            Task {
                notify("Merging \(rest.count + 1) chats into \"\(k.title)\"…", done: false)
                notify(await Merger.shared.merge(keep: k, others: rest) ?? "Merged into \"\(k.title)\".", done: true)
                queueBuddies()
            }
        case .moveHere(let chat):
            Task {
                guard let c = await self.chat(chat) else { return }
                notify(await c.moveHere(), done: true)
                queueBuddies()
            }
        case .addGroup(let name):
            AppState.shared.addGroup(name)
        case .renameGroup(let old, let new):
            AppState.shared.renameGroup(old, to: new)
        case .deleteGroup(let name):
            AppState.shared.deleteGroup(name)
        case .moveGroup(let name, let by):
            AppState.shared.moveGroup(name, by: by)
        case .setStyle(let chat, let icon, let wall, let tint):
            if let icon, IconCatalog.contains(icon) { BuddyIcons.set(icon, for: chat) }
            if let wall, IconCatalog.contains(wall) { BuddyIcons.setWall(wall, for: chat) }
            if let t = tint.flatMap(Tint.named) { Tints.keep(t, for: chat) }
            queueBuddies()
        case .setProfile(let icon, let motif, let color):
            let book = BuddyIconBook.shared
            if let icon, IconCatalog.contains(icon) { book.mine = icon }
            if let motif, IconCatalog.contains(motif) { book.wallMotif = motif }
            if let t = color.flatMap(Tint.named) { book.tint = t }
        case .setDefaultModel(let alias):
            // Older phones don't say which agent: the one whose models include it, else the new-chat one.
            let agent = alias.isEmpty ? Self.settingsAgent
                : Backends.all.first { $0.models.contains { $0.alias == alias } }
            guard let agent else { return }
            Models.setDefault(alias, for: agent.id)
            queueBuddies()
        case .setYolo(let on):
            Paths.defaults.set(on, forKey: Chat.yoloKey)
            queueBuddies()
        case .pushToken(let token, let sandbox):
            Push.save(token.map { Push.Target(token: $0, sandbox: sandbox) })
        case .ping:
            phone.channel.send(Wire.Update.pong)
        }
    }

    // MARK: Push

    /// Phone push settings, kept in preferences.
    enum Push {
        struct Target: Codable, Equatable {
            var token: String
            var sandbox: Bool
        }

        static let key = "phonePush"

        static var target: Target? {
            Paths.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Target.self, from: $0) }
        }

        static func save(_ t: Target?) {
            guard t != target else { return }
            Log.info("phone bridge: push \(t == nil ? "off" : "on")")
            if let t, let d = try? JSONEncoder().encode(t) { Paths.defaults.set(d, forKey: key) }
            else { Paths.defaults.removeObject(forKey: key) }
        }
    }

    /// Asks the relay to push the note to the paired phone, sealed so only the phone can read it.
    func pushDone(_ note: PushNote) {
        guard relayPushes, let relay, let pairing, let t = Push.target,
              let sealed = try? pairing.relayKeys.sealPush(note) else { return }
        relay.sendNote(["notify": sealed, "token": t.token, "env": t.sandbox ? "sandbox" : "production"])
    }

    /// The relay's notes: whether it can push, and when the phone's token stopped working.
    private func relayNote(_ note: [String: String]) {
        switch note["push"] {
        case "on": relayPushes = true
        case "gone": Push.save(nil)
        default: break
        }
    }

    /// A message from a phone. A chat open elsewhere (like a terminal) can't take it,
    /// so the phone hears why instead of the message vanishing.
    private func deliver(_ text: String, shown: String?, files: [Wire.Attachment], to chat: String, from phone: Phone) {
        if AppState.shared.runningElsewhere(chat) {
            let title = AppState.shared.buddy(chat)?.title ?? "This chat"
            phone.channel.send(Wire.Update.notice(
                text: "\"\(title)\" is open somewhere else, like a terminal, so your message wasn't sent. Use Move Here to carry it on in SIM.",
                done: true))
            return queueBuddies()
        }
        if let b = AppState.shared.buddy(chat), !Backends.get(b.backend).signedIn {
            phone.channel.send(Wire.Update.notice(
                text: "Connect \(Backends.get(b.backend).name) in Agents on your Mac to keep chatting in \"\(b.title)\". Your message wasn't sent.",
                done: true))
            return queueBuddies()
        }
        guard let urls = Self.save(files) else {
            return phone.channel.send(Wire.Update.notice(text: "Your Mac couldn't save those files.", done: true))
        }
        let shownText = Self.shown(text, shown: shown, files: files)
        Task { await self.chat(chat)?.send(text, files: urls, shown: shownText) }
    }

    /// What the message's line shows: `shown` or the text, then the files by name
    /// (not where the Mac saved them). Nil when that's just the text.
    nonisolated static func shown(_ text: String, shown: String?, files: [Wire.Attachment]) -> String? {
        guard shown != nil || !files.isEmpty else { return nil }
        let head = shown ?? text
        guard !files.isEmpty else { return head }
        let names = files.map { "- " + $0.safeName }.joined(separator: "\n")
        return (head.isEmpty ? "" : head + "\n\n") + "Attached:\n" + names
    }

    /// Starts a chat from a phone and tells it the chat's id once there is one.
    private func startChat(request: String, text: String, shown: String?, files: [Wire.Attachment],
                           group: String?, agent: BackendID?, for phone: Phone) {
        let pick = agent.map(Backends.get).flatMap { $0.signedIn ? $0 : nil } ?? Backends.forNewChat
        guard let pick else {
            return phone.channel.send(Wire.Update.notice(text: "Connect an agent in Agents on your Mac to start a chat.", done: true))
        }
        guard let urls = Self.save(files) else {
            return phone.channel.send(Wire.Update.notice(text: "Your Mac couldn't save those files.", done: true))
        }
        Backends.picked(pick.id)
        let c = Chat(ref: .fresh(agent: pick.id))
        if let group, AppState.shared.groups.groups.contains(group) { c.group = group }
        c.send(text, files: urls, shown: Self.shown(text, shown: shown, files: files))
        IMWindows.show(c)
        Task {
            guard await Handoff.wait(seconds: 120, until: { c.sessionId != nil }), let id = c.sessionId else {
                return phone.channel.send(Wire.Update.notice(text: "The new chat didn't start. Try again from your Mac.", done: true))
            }
            phone.channel.send(Wire.Update.opened(request: request, chat: id))
            queueBuddies()
        }
    }

    /// Tells every phone, unless `text` is nil.
    private func notify(_ text: String?, done: Bool) {
        guard let text else { return }
        for p in phones.values { p.channel.send(Wire.Update.notice(text: text, done: done)) }
    }

    // MARK: Buddies

    private var profile: Wire.Profile {
        let b = BuddyIconBook.shared
        return Wire.Profile(name: Me.name, icon: b.mine, wallMotif: b.wallMotif, wallColor: b.tint.name, firstName: Me.firstName)
    }

    private var settings: Wire.Settings {
        let agent = Self.settingsAgent
        let alias = Models.fallback(for: agent.id)
        return Wire.Settings(groups: AppState.shared.groups.groups, defaultModel: alias ?? "",
                             defaultModelLabel: alias.map { Models.label($0, on: agent) }, models: agent.models,
                             agents: Backends.info, yolo: Chat.yolo)
    }

    /// The agent whose models and default the phone's settings show: the one new chats start on.
    private static var settingsAgent: any AgentBackend { Backends.forNewChat ?? Backends.all[0]
    }

    private var buddies: [Wire.Buddy] {
        let s = AppState.shared
        return s.groups.groups.flatMap { g in
            (s.members[g] ?? []).map { b in
                Wire.Buddy(id: b.id, screenName: ScreenNames.name(for: b.id) ?? Chat.defaultScreenName, title: b.title,
                           group: g, online: s.isOnline(b.id), busy: s.isWorking(b.id),
                           tint: Tints.tint(for: b.id).name, icon: BuddyIcons.icon(for: b.id),
                           model: Self.modelLabel(b.id), modelOverride: Models.override(for: b.id),
                           pace: s.paces[b.id], wall: BuddyIcons.wall(for: b.id),
                           elsewhere: s.liveElsewhere.contains(b.id) ? true : nil,
                           agent: b.backend.rawValue, signedOut: Backends.get(b.backend).signedIn ? nil : true,
                           invited: InvitedBuddies.shared.name(for: b.id) != nil ? true : nil)
            }
        }
    }

    /// The open chat's model tag, else what a closed chat would run.
    private static func modelLabel(_ id: String) -> String? {
        guard let b = AppState.shared.buddy(id) else { return nil }
        let agent = Backends.get(b.backend)
        return Chat.live(id)?.modelLabel ?? Models.resolved(Models.override(for: id), on: agent.id).map { Models.label($0, on: agent) }
    }

    /// Sends the buddy list to every phone whenever it changes. Open chats'
    /// models are read through `buddies`, so a model switch pushes too.
    private func watchBuddies() {
        guard !watchingBuddies else { return }
        watchingBuddies = true
        observe { [weak self] in _ = self?.buddies; _ = self?.profile; _ = self?.settings } changed: { [weak self] in
            self?.queueBuddies()
        }
    }

    /// Sends the profile, settings and buddy list to every phone shortly, once per burst of changes.
    func queueBuddies() {
        guard !buddiesQueued else { return }
        buddiesQueued = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            buddiesQueued = false
            let p = profile, b = buddies, st = settings
            for phone in phones.values {
                phone.channel.send(Wire.Update.profile(p))
                phone.channel.send(Wire.Update.settings(st))
                phone.channel.send(Wire.Update.buddies(b))
            }
        }
    }

    func sendUsage(_ limits: UsageLimits, for agent: BackendID) {
        for phone in phones.values {
            phone.channel.send(Wire.Update.agentUsage(agent: agent.rawValue, limits: limits))
            if agent == Self.settingsAgent.id { phone.channel.send(Wire.Update.usage(limits)) }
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
        queueBuddies()   // the buddy list now reads this chat's model
        observe { _ = c.lines; _ = c.answered; _ = c.typing; _ = c.verb; _ = c.motionPace; _ = c.helpers; _ = c.sideAnswers } changed: { [weak self, weak c] in
            guard let self, let c else { return }
            Task { @MainActor in self.push(c, id) }
        }
    }

    /// Sends each phone with the chat open what changed since it last heard.
    private func push(_ c: Chat, _ id: String) {
        let lines = c.lines.map { Self.wire($0, answered: c.answered.contains($0.id)) }
        let status = Wire.Status(busy: c.typing, verb: c.verb.lowercased(), pace: c.motionPace == Pace.normal ? nil : c.motionPace,
                                 helpers: c.helpers.isEmpty ? nil : c.helpers, sideAnswers: c.sideAnswers == 0 ? nil : c.sideAnswers)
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

    /// Where files sent from a phone are kept, one folder per message.
    nonisolated static let inbox = Paths.appSupport.appendingPathComponent("Phone Inbox", isDirectory: true)

    /// Saves a phone's files into a new folder in `inbox`, or nil if one couldn't be written
    /// or they add up to more than `Wire.Attachment.maxTotal`.
    nonisolated static func save(_ files: [Wire.Attachment], in root: URL = inbox) -> [URL]? {
        guard files.reduce(0, { $0 + $1.data.count }) <= Wire.Attachment.maxTotal else { return nil }
        let dir = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var taken = Set<String>()
            return try files.map { f in
                var name = f.safeName, n = 2
                let ext = (name as NSString).pathExtension, stem = (name as NSString).deletingPathExtension
                while taken.contains(name) { name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"; n += 1 }
                taken.insert(name)
                let url = dir.appendingPathComponent(name)
                try f.data.write(to: url)
                return url
            }
        } catch {
            return nil
        }
    }

    /// `answered` is the chat's own mark, as the Mac's cards show it.
    static func wire(_ l: ChatLine, answered: Bool) -> Wire.Line {
        let kind: Wire.Line.Kind = switch l.kind {
        case .me: .me
        case .agent: .agent
        case .system, .note: .system
        case .step: .step
        case .error: .error
        }
        let card = l.choices != nil || l.split != nil
        return Wire.Line(id: l.id.uuidString, kind: kind, text: l.kind == .me ? MessageHTML.plain(l.text) : l.body,
                         choices: l.choices, split: l.split, answered: card ? answered : nil)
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

/// One connected phone, on the local network or through the relay, and what it has been sent.
@MainActor
private final class Phone {
    let channel: any FrameChannel
    var open: Set<String> = []
    var sent: [String: [Wire.Line]] = [:]
    var status: [String: Wire.Status] = [:]

    init(channel: any FrameChannel) { self.channel = channel }

    func forget() {
        open = []
        sent = [:]
        status = [:]
    }
}
