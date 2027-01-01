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
    /// The Mac has sent its profile, so the name in it is real.
    private(set) var hasProfile = false
    private(set) var buddies: [Wire.Buddy] = []
    private(set) var lines: [String: [Wire.Line]] = [:]
    private(set) var status: [String: Wire.Status] = [:]
    /// The account's usage limits, as the Mac last heard them.
    /// The new-chat agent's usage, from Macs before per-agent usage.
    private(set) var usage: UsageLimits?
    /// Each agent's usage, by `AgentInfo.id`.
    private(set) var usageByAgent: [String: UsageLimits] = [:]

    /// A buddy's own agent's usage, else the one older Macs send.
    func usage(for agent: String?) -> UsageLimits? { agent.flatMap { usageByAgent[$0] } ?? usage }
    /// Reaching the Mac through the relay rather than the local network.
    private(set) var viaRelay = false
    /// What the Mac said it can do beyond the wire version; see `Wire.Feature`.
    private(set) var features: Set<String> = []
    /// The Mac takes files with messages.
    var canAttach: Bool { demo || features.contains(Wire.Feature.attachments) }
    /// The Mac takes new chat, delete, groups, merge, styles, profile and default model.
    var canManage: Bool { demo || features.contains(Wire.Feature.manage) }
    /// Groups and the default model, from Macs that send them.
    private(set) var settings: Wire.Settings?
    /// The latest notice from the Mac, shown until it's replaced or dismissed.
    var notice: Notice?
    /// The models a new chat can run, as the Mac lists them; older Macs don't, so the
    /// list they ran stands in.
    var models: [AgentModel] { settings?.models ?? AgentModel.fromOlderMacs }

    /// The models a buddy's own agent can run.
    func models(for agent: String?) -> [AgentModel] {
        settings?.agents?.first { $0.id == agent }?.models ?? models
    }
    /// Agents a new chat can start on, the Mac's pick first; empty from older Macs.
    var readyAgents: [AgentInfo] { settings?.agents?.filter(\.signedIn) ?? [] }
    /// False only when the Mac says no agent is signed in.
    var canStartChat: Bool { settings?.agents.map { $0.contains(where: \.signedIn) } ?? true }

    /// A buddy's agent icon; chats from older Macs don't say, and nil from Macs before icons.
    func agentIcon(_ id: String?) -> String? {
        let agents = settings?.agents ?? []
        return (agents.first { $0.id == id } ?? (id == nil && agents.count == 1 ? agents.first : nil))?.icon
    }

    /// Whether a buddy's agent can do `c`. Macs that don't list capabilities could
    /// do everything, and ones before model lists (nil `models`) always saved memory.
    func agentCan(_ c: AgentCapability, _ id: String?) -> Bool {
        guard let agents = settings?.agents, let a = agents.first(where: { $0.id == id }) ?? (id == nil ? agents.first : nil)
        else { return true }
        return a.capabilities.contains(c.rawValue) || (c == .memory && a.models == nil)
    }

    /// What a buddy's agent is called; chats from older Macs ran the only agent there was.
    func agentName(_ id: String?) -> String {
        settings?.agents?.first { $0.id == id }?.name ?? "The agent"
    }
    /// A chat whose "done" notification was tapped, for the Buddy List to open.
    var tappedChat: String?
    /// The Mac sends pushes when a buddy is done.
    var canPush: Bool { features.contains(Wire.Feature.push) }

    /// Chats started from here by request id, once the Mac has given them an id.
    private(set) var started: [String: String] = [:]

    struct Notice: Equatable, Identifiable {
        let id = UUID()
        let text: String
        /// False while the Mac is still working on it.
        let done: Bool
    }

    /// The connection in use: the local one when it's up, otherwise the relay.
    @ObservationIgnored private var channel: (any FrameChannel)? { didSet { reachable = channel != nil } }
    /// A connection to the Mac is up and answering.
    private(set) var reachable = false
    /// Pings the Mac while the app is in front, to notice it stopped answering.
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var lan: WireChannel?
    @ObservationIgnored private var relay: RelayChannel?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var lanRetry: Task<Void, Never>?
    @ObservationIgnored private var relaySoon: Task<Void, Never>?
    @ObservationIgnored private var verifying: Task<Void, Never>?
    @ObservationIgnored private var wantsOn = false
    /// When the current attempt to connect began, for timing it.
    @ObservationIgnored private var connectStarted: Date?
    @ObservationIgnored private var openChats: Set<String> = []
    /// Counts buddy list updates, so a refresh can tell when a fresh one lands.
    @ObservationIgnored private var buddyUpdates = 0
    /// Counts messages from the Mac, so a check can tell the connection still works.
    @ObservationIgnored private var heard = 0
    let demo = UserDefaults.standard.bool(forKey: "demo")

    var macName: String? { pairing?.service }

    /// Handles a scanned pairing link, then signs on.
    func pair(with url: URL) -> Bool {
        guard let p = Pairing(url: url) else { return false }
        pair(p)
        return true
    }

    /// Paired with a Mac (or showing sample data): the app opens on the Buddy List.
    var paired: Bool { pairing != nil || demo }

    func pair(_ p: Pairing) {
        disconnect()
        PairingStore.save(p)
        pairing = p
        problem = nil
        Events.record("phone.paired", ["relay": p.relay == nil ? "default" : "custom"])
        signOn()
    }

    func signOn() {
        problem = nil
        wantsOn = true
        Events.record("phone.sign_on")
        if demo {
            apply(.buddies(Sample.buddies))
            apply(.usage(Sample.usage))
            return
        }
        connect()
    }

    private func signOff() {
        if wantsOn { Events.record("phone.sign_off") }
        wantsOn = false
        disconnect()
        signedOn = false
        buddies = []
        lines = [:]
        status = [:]
        openChats = []
        features = []
        settings = nil
        notice = nil
        started = [:]
        hasProfile = false
    }

    /// The Mac rejected this phone's pairing: forget it and go back to Pair, saying why.
    private func broken(_ why: String) {
        Events.record("phone.pairing_broken")
        unpair()
        problem = why
    }

    /// Forgets the Mac: disconnects and deletes the pairing, back to the Pair screen.
    func unpair() {
        if canPush { channel?.send(Wire.Action.pushToken(token: nil, sandbox: Push.sandbox)) }
        Push.shared.disable()
        signOff()
        Events.record("phone.unpaired")
        PairingStore.clear()
        pairing = nil
        problem = nil
    }

    /// Coming back to the foreground: reconnects if the link dropped, otherwise
    /// asks the Mac for the latest buddy list and gives up on a connection that
    /// doesn't answer.
    func resume() {
        guard wantsOn, !demo else { return }
        guard let c = channel else { return connect() }
        guard c.isReady else { return lost(c) }
        let before = heard
        sayHello()
        verifying?.cancel()
        verifying = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, !Task.isCancelled, self.channel === c, self.heard == before else { return }
            self.lost(c)
        }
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
        while buddyUpdates == before, channel != nil || connecting, ContinuousClock.now < deadline {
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

    func isOpen(_ chat: String) -> Bool { openChats.contains(chat) }

    /// The Mac can be reached right now; when it can't, nothing is sent or held.
    var macReachable: Bool { demo || reachable }

    static let unreachable = "Can't reach your Mac right now. Try again once it's awake and SIM is open."

    /// While the app is in front, pings a Mac that answers pings every 15 seconds
    /// and drops a connection that stays silent, so a sleeping Mac shows as unreachable.
    func setActive(_ active: Bool) {
        heartbeat?.cancel()
        heartbeat = nil
        guard active, !demo else { return }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self, !Task.isCancelled else { return }
                guard let c = self.channel, c.isReady, self.features.contains(Wire.Feature.ping) else { continue }
                let before = self.heard
                c.send(Wire.Action.ping)
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled, self.channel === c, self.heard == before else { continue }
                Events.record("link.silent")
                self.lost(c)
            }
        }
    }

    /// Gives the Mac this device's push token, once both are ready.
    func sendPushToken() {
        guard canPush, let token = Push.shared.token else { return }
        channel?.send(Wire.Action.pushToken(token: token, sandbox: Push.sandbox))
    }

    func close(_ chat: String) {
        openChats.remove(chat)
        channel?.send(Wire.Action.close(chat: chat))
    }

    /// Sends now, or holds the message until a connection is up. Returns false
    /// if it couldn't be sent or held.
    @discardableResult
    func send(_ text: String, to chat: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        if demo {
            apply(.transcript(chat: chat, lines: Sample.answering(lines[chat] ?? [])
                + [Wire.Line(id: UUID().uuidString, kind: .me, text: t)]))
            Sample.reply(to: t, in: chat, link: self)
            return true
        }
        guard let c = channel, c.isReady else { return false }
        c.send(Wire.Action.send(chat: chat, text: t))
        return true
    }

    /// Sends a message with files, or with `shown`, a shorter text for its line (like a
    /// long paste's placeholder). These aren't held while disconnected (files can be
    /// large), so this returns false then and the composer keeps them.
    @discardableResult
    func send(_ text: String, shown: String?, files: [Wire.Attachment], to chat: String) -> Bool {
        guard !files.isEmpty || shown != nil else { return send(text, to: chat) }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if demo {
            apply(.transcript(chat: chat, lines: Sample.answering(lines[chat] ?? [])
                + [Wire.Line(id: UUID().uuidString, kind: .me, text: Self.shown(t, shown: shown, files: files))]))
            Sample.reply(to: t, in: chat, link: self)
            return true
        }
        guard canAttach, let c = channel, c.isReady else { return false }
        c.send(Wire.Action.message(chat: chat, text: t, shown: shown, files: files))
        if !files.isEmpty {
            Events.record("attach.send", ["count": String(files.count),
                                          "kb": String(files.reduce(0) { $0 + $1.data.count } / 1024)])
        }
        return true
    }

    /// How a line from here reads: `shown` or the text, then the files by name.
    static func shown(_ text: String, shown: String?, files: [Wire.Attachment]) -> String {
        let head = shown ?? text
        guard !files.isEmpty else { return head }
        return (head.isEmpty ? "" : head + "\n\n") + "Attached:\n" + files.map { "- " + $0.safeName }.joined(separator: "\n")
    }

    // MARK: Managing chats (Feature.manage)

    /// Starts a chat with a first message. Returns the request id; `started[id]` is the
    /// chat once the Mac has made it. Nil when not connected.
    func newChat(_ text: String, shown: String? = nil, files: [Wire.Attachment] = [], group: String? = nil,
                 agent: String? = nil) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || !files.isEmpty else { return nil }
        let request = UUID().uuidString
        if demo {
            let id = "new-" + request.prefix(8)
            buddies.append(Wire.Buddy(id: id, screenName: "NewBuddy", title: String(t.prefix(40)),
                                      group: group ?? buddies.first?.group ?? "Buddies", online: true, busy: true,
                                      tint: "sky", icon: "robot"))
            apply(.transcript(chat: id, lines: [Wire.Line(id: UUID().uuidString, kind: .me,
                                                          text: Self.shown(t, shown: shown, files: files))]))
            started[request] = id
            return request
        }
        guard canManage, let c = channel, c.isReady else { return nil }
        c.send(Wire.Action.newChat(request: request, text: t, shown: shown, files: files, group: group, agent: agent))
        return request
    }

    /// `summarize` saves a summary to the project's memory and moves the chat to the
    /// Trash; otherwise `permanently` picks between the Trash and gone for good.
    func delete(_ chat: String, summarize: Bool, permanently: Bool = false) {
        if demo { buddies.removeAll { $0.id == chat }; return }
        manage(.delete(chat: chat, summarize: summarize, permanently: permanently))
    }

    /// Summarizes `others` into `keep` and moves them to the Trash.
    func merge(keep: String, others: [String]) {
        if demo { buddies.removeAll { others.contains($0.id) }; return }
        manage(.merge(keep: keep, others: others))
    }

    /// Carries a chat open elsewhere (like a terminal) on in SIM, once it's idle there.
    func moveHere(_ chat: String) {
        if demo { edit(chat) { $0.elsewhere = nil }; return }
        manage(.moveHere(chat: chat))
    }

    func addGroup(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        if demo { settings = Wire.Settings(groups: groupNames + [n]); return }
        manage(.addGroup(name: n))
    }

    func renameGroup(_ old: String, to new: String) {
        let n = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != old else { return }
        if demo {
            settings = Wire.Settings(groups: groupNames.map { $0 == old ? n : $0 })
            for b in buddies where b.group == old { edit(b.id) { $0.group = n } }
            return
        }
        manage(.renameGroup(old: old, new: n))
    }

    /// Its buddies move to the default group, "Buddies", as on the Mac.
    func deleteGroup(_ name: String) {
        if demo {
            settings = Wire.Settings(groups: groupNames.filter { $0 != name })
            for b in buddies where b.group == name { edit(b.id) { $0.group = "Buddies" } }
            return
        }
        manage(.deleteGroup(name: name))
    }

    /// Up is negative.
    func moveGroup(_ name: String, by offset: Int) {
        if demo {
            var g = groupNames
            guard let i = g.firstIndex(of: name) else { return }
            let j = min(max(i + offset, 0), g.count - 1)
            g.insert(g.remove(at: i), at: j)
            settings = Wire.Settings(groups: g)
            return
        }
        manage(.moveGroup(name: name, by: offset))
    }

    /// Nil leaves that part as it is.
    func setStyle(_ chat: String, icon: String? = nil, wall: String? = nil, tint: String? = nil) {
        if demo {
            edit(chat) { b in
                if let icon { b.icon = icon }
                if let wall { b.wall = wall }
                if let tint { b.tint = tint }
            }
            return
        }
        manage(.setStyle(chat: chat, icon: icon, wall: wall, tint: tint))
    }

    /// Empty goes back to the CLI's own default.
    /// Only for a Mac that sends `yolo` in its settings.
    func setYolo(_ on: Bool) {
        settings?.yolo = on
        if !demo { manage(.setYolo(on: on)) }
    }

    func setDefaultModel(_ alias: String) {
        if demo {
            settings = Wire.Settings(groups: groupNames, defaultModel: alias,
                                     defaultModelLabel: models.first { $0.alias == alias }?.label, models: settings?.models)
            return
        }
        manage(.setDefaultModel(alias: alias))
    }

    private func manage(_ a: Wire.Action) {
        guard canManage, let c = channel, c.isReady else {
            notice = Notice(text: Self.unreachable, done: true)
            return
        }
        c.send(a)
    }

    func stop(_ chat: String) {
        if demo {
            Sample.cancel(chat)
            apply(.status(chat: chat, Wire.Status(busy: false, verb: "")))
            return
        }
        channel?.send(Wire.Action.stop(chat: chat))
    }

    /// Nil goes back to the default model.
    func setModel(_ alias: String?, for chat: String) {
        if demo {
            edit(chat) { b in
                b.modelOverride = alias
                b.model = alias.flatMap { a in models.first { $0.alias == a }?.label }
            }
            return
        }
        channel?.send(Wire.Action.setModel(chat: chat, alias: alias))
    }

    /// Starts the new chat that `line`'s split offer suggested.
    func acceptSplit(_ line: String, in chat: String) {
        if demo {
            let moved = lines[chat]?.first { $0.id == line }?.split.map { "Moved \($0.topic) to a new chat." }
            apply(.transcript(chat: chat, lines: Sample.answering(lines[chat] ?? [])
                + [Wire.Line(id: UUID().uuidString, kind: .system, text: moved ?? "Moved to a new chat.")]))
            return
        }
        channel?.send(Wire.Action.acceptSplit(chat: chat, line: line))
    }

    func rename(_ chat: String, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        if demo { edit(chat) { $0.screenName = n }; return }
        channel?.send(Wire.Action.rename(chat: chat, name: n))
    }

    func move(_ chat: String, to group: String) {
        if demo { edit(chat) { $0.group = group }; return }
        channel?.send(Wire.Action.move(chat: chat, group: group))
    }

    /// Changes a demo buddy in place, as the Mac would and then resend the list.
    private func edit(_ chat: String, _ change: (inout Wire.Buddy) -> Void) {
        guard let i = buddies.firstIndex(where: { $0.id == chat }) else { return }
        change(&buddies[i])
    }

    func buddy(_ id: String) -> Wire.Buddy? { buddies.first { $0.id == id } }

    /// Every group name: the Mac's order, including empty groups, when it sends it,
    /// else the order buddies first name them.
    var groupNames: [String] {
        var order = settings?.groups ?? []
        for b in buddies where !order.contains(b.group) { order.append(b.group) }
        return order
    }

    /// Groups in order, each with its buddies.
    var groups: [(name: String, buddies: [Wire.Buddy])] {
        groupNames.map { g in (g, buddies.filter { $0.group == g }) }
    }

    func apply(_ u: Wire.Update) {
        switch u {
        case .version(let v):
            if let why = Wire.versionProblem(mac: v, phone: Wire.version) {
                return dropped(why, event: "version", ["mac": String(v), "phone": String(Wire.version)])
            }
        case .profile(let p):
            profile = p
            hasProfile = true
        case .buddies(let b):
            // Forget chats deleted on the Mac: ones that were listed and aren't now. A chat
            // started here can be open before the Mac lists it, so absence alone isn't enough.
            let gone = Set(buddies.map(\.id)).subtracting(b.map(\.id))
            buddies = b
            buddyUpdates += 1
            openChats.subtract(gone)
            lines = lines.filter { !gone.contains($0.key) }
            status = status.filter { !gone.contains($0.key) }
            if wantsOn { signedOn = true }
        case .transcript(let chat, let l): lines[chat] = l
        case .tail(let chat, let from, let l):
            lines[chat] = Array((lines[chat] ?? []).prefix(from)) + l
        case .status(let chat, let s):
            status[chat] = s
            // Helpers and side answers still running after the turn count as working.
            let working = s.busy || !(s.helpers ?? []).isEmpty || (s.sideAnswers ?? 0) > 0
            if let i = buddies.firstIndex(where: { $0.id == chat }) { buddies[i].busy = working }
        case .usage(let l): usage = l
        case .agentUsage(let agent, let l): usageByAgent[agent] = l
        case .features(let f):
            features = Set(f)
            if canPush { Push.shared.enable() }
        case .settings(let st): settings = st
        case .opened(let request, let chat): started[request] = chat
        case .notice(let text, let done): notice = Notice(text: text, done: done)
        case .pong: break
        }
    }

    // MARK: Connection

    /// Tries for 20 seconds before giving up: the local network first, then
    /// the relay too if that's slow. The first local try can fail while iOS asks
    /// for local network access, so later tries pick up the answer.
    private func connect() {
        guard let pairing, channel == nil, !connecting else { return }
        connecting = true
        connectStarted = .now
        tryLAN()
        relaySoon = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled, self.channel == nil else { return }
            self.tryRelay()
        }
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard let self, !Task.isCancelled, self.connecting else { return }
            self.dropped("Couldn't reach SIM on \(pairing.service). Make sure it's open, or pair again.", event: "unreachable")
        }
    }

    /// One try on the local network, given 12 seconds to come up.
    private func tryLAN() {
        guard let pairing, lan == nil, wantsOn else { return }
        let endpoint = NWEndpoint.service(name: pairing.service, type: Pairing.serviceType, domain: "local.", interface: nil)
        let c = WireChannel(NWConnection(to: endpoint, using: pairing.parameters()))
        lan = c
        c.onState = { [weak self, weak c] s in
            guard let self, let c, c === self.lan else { return }
            switch s {
            case .ready: self.use(c)
            case .refused:
                Events.record("link.dropped", ["reason": "refused"])
                self.broken("\(pairing.service) didn't accept this phone. Pair again from SIM on your Mac.")
            case .failed, .cancelled: self.lanLost()
            // Usually the Mac isn't reachable yet; keep trying until the timeout.
            default: break
            }
        }
        c.onMessage = { [weak self] in self?.receive($0) }
        c.start()
        lanRetry = Task { [weak self, weak c] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, let c, !Task.isCancelled, c === self.lan, !c.isReady else { return }
            self.lanLost()
        }
    }

    /// The local connection failed or never came up. A drop hands over to the
    /// relay right away; either way the local network keeps getting retried so
    /// it can take back over.
    private func lanLost() {
        let wasInUse = channel != nil && channel === lan
        let c = lan
        lan = nil
        c?.cancel()
        if wasInUse {
            Events.record("link.lost", ["via": "local"])
            channel = nil
            tryRelay()
            connect()
            return
        }
        let delay: Duration = channel == nil ? .seconds(2) : .seconds(20)
        lanRetry = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, self.lan == nil else { return }
            self.tryLAN()
        }
    }

    /// A connection that looked up stopped working: drop it and connect again.
    private func lost(_ c: any FrameChannel) {
        if c === lan { return lanLost() }
        guard c === relay else { return }
        Events.record("link.lost", ["via": "relay"])
        relay = nil
        c.cancel()
        channel = nil
        viaRelay = false
        connecting = false
        connect()
    }

    private func tryRelay() {
        guard let pairing, relay == nil, wantsOn else { return }
        let r = RelayChannel(url: pairing.relayURL, role: .phone, keys: pairing.relayKeys)
        relay = r
        r.onState = { [weak self, weak r] s in
            guard let self, let r, r === self.relay else { return }
            switch s {
            case .ready:
                // Also sent when the Mac rejoins, so this resyncs too.
                if self.lan?.isReady != true { self.use(r) }
            case .waiting where self.channel === r:
                // The Mac left the relay; drop it until the next sign on.
                Events.record("link.lost", ["via": "relay", "reason": "mac left"])
                self.channel = nil
                self.viaRelay = false
                self.connecting = false
                self.connect()
            default: break
            }
        }
        r.onMessage = { [weak self] in self?.receive($0) }
        r.start()
    }

    /// Switches to a connection that just came up. The local one wins over the relay.
    private func use(_ c: any FrameChannel) {
        channel = c
        viaRelay = c is RelayChannel
        connecting = false
        problem = nil
        var facts = ["via": viaRelay ? "relay" : "local"]
        if let connectStarted {
            facts["seconds"] = String(format: "%.1f", Date.now.timeIntervalSince(connectStarted))
            self.connectStarted = nil
        }
        Events.record("link.connected", facts)
        timeout?.cancel()
        relaySoon?.cancel()
        if c === lan, let r = relay {
            relay = nil
            r.cancel()
        }
        sayHello()
        for chat in openChats { c.send(Wire.Action.open(chat: chat)) }
    }

    private func receive(_ d: Data) {
        heard += 1
        guard let u = try? JSONDecoder().decode(Wire.Update.self, from: d) else { return }
        apply(u)
    }

    /// The Mac answers with the profile and buddy list.
    private func sayHello() {
        channel?.send(Wire.Action.hello(device: UIDevice.current.name, version: Wire.version))
    }

    /// `event` names the cause for diagnostics; the wording in `why` is for the person.
    private func dropped(_ why: String?, event: String, _ facts: [String: String] = [:]) {
        Events.record("link.dropped", facts.merging(["reason": event]) { a, _ in a })
        disconnect()
        if let why { problem = why }
        // Stay on the Buddy List through a drop; coming back to the app reconnects.
    }

    private func disconnect() {
        timeout?.cancel()
        verifying?.cancel()
        lanRetry?.cancel()
        relaySoon?.cancel()
        connecting = false
        viaRelay = false
        channel = nil
        let l = lan, r = relay
        lan = nil
        relay = nil
        l?.cancel()
        r?.cancel()
    }
}

/// Sample buddies and replies, for screenshots and trying the app without a Mac.
@MainActor
enum Sample {
    static let buddies: [Wire.Buddy] = {
        func b(_ id: String, _ name: String, _ title: String, _ group: String, _ tint: String, _ icon: String,
               online: Bool = true, busy: Bool = false) -> Wire.Buddy {
            Wire.Buddy(id: id, screenName: name, title: title, group: group, online: online, busy: busy,
                       tint: tint, icon: icon)
        }
        return [
            b("s1", "ScriptGoblin", "Fix the flaky upload test", "Buddies", "forest", "pumpkin"),
            b("s2", "ChatWizard_Ghost", "Plan the spring garden", "Buddies", "plum", "ghost"),
            b("s3", "TruckHaggler99", "Compare dealer quotes", "Buddies", "rust", "pickup_truck", busy: true),
            b("s4", "PixelPal", "Sprite cleanup", "Side Projects", "indigo", "artist_palette"),
            b("s5", "OldNotes", "Recipe ideas", "Offline", "olive", "cooking", online: false),
        ]
    }()

    static let usage = UsageLimits(windows: [
        .init(kind: "five_hour", used: 0.42, resets: .now.addingTimeInterval(2 * 3600), status: "allowed"),
        .init(kind: "seven_day", used: 0.78, resets: .now.addingTimeInterval(4 * 86400), status: "allowed"),
    ])

    /// A photo and a file waiting in the composer.
    static var picks: [PendingAttachment] {
        let size = CGSize(width: 400, height: 300)
        let photo = UIGraphicsImageRenderer(size: size).image { c in
            UIColor.systemTeal.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            UIColor.systemYellow.setFill()
            c.cgContext.fillEllipse(in: CGRect(x: 250, y: 40, width: 90, height: 90))
            UIColor.systemGreen.setFill()
            c.fill(CGRect(x: 0, y: 210, width: 400, height: 90))
        }
        return [PendingAttachment(image: photo, name: "Photo 14.32.05"),
                PendingAttachment(data: Data("notes".utf8), name: "garden-plan.pdf")]
    }

    static func transcript(for chat: String) -> [Wire.Line] {
        [
            Wire.Line(id: "\(chat)-1", kind: .me, text: "hey, where did we leave off?"),
            Wire.Line(id: "\(chat)-2", kind: .agent, text: "We'd narrowed it down to two options. I wrote both up in the notes file."),
            Wire.Line(id: "\(chat)-3", kind: .agent, text: "Want me to keep going with the first one?"),
            Wire.Line(id: "\(chat)-4", kind: .me, text: "yes. what's left on it?"),
            Wire.Line(id: "\(chat)-5", kind: .agent, text: "", choices: Choices(
                question: "Which fix should go in first?",
                options: ["Retry with backoff (Recommended)", "Longer timeout", "Mock the server"]), answered: true),
            Wire.Line(id: "\(chat)-6", kind: .me, text: "Retry with backoff"),
            Wire.Line(id: "\(chat)-7", kind: .agent, text: formatted),
            Wire.Line(id: "\(chat)-8", kind: .me, text: "nice. also, can you plan my spring garden beds?"),
            Wire.Line(id: "\(chat)-9", kind: .agent, text: "That sounds like a separate goal from the upload test.",
                      split: SplitOffer(topic: "Spring garden beds",
                                        brief: "Plan the raised beds for spring: layout, what to plant, and when."),
                      answered: false),
            Wire.Line(id: "\(chat)-10", kind: .agent, text: "Meanwhile, for the test:", choices: Choices(
                question: "Which checks should the retry test keep?",
                options: ["Upload completes", "Progress reaches 100%", "No duplicate requests"], multiple: true),
                      answered: false),
        ]
    }

    /// A reply that uses most of the Markdown an agent sends.
    private static let formatted = """
    ### Upload test
    The flaky run is **fixed**: 20 of 20 passed with *retry and backoff*.
    - Retries up to `3` times
    - Waits 0.5 s, then 1 s, then 2 s

    | Run | Before | After |
    |---|---|---|
    | Local | 14/20 | 20/20 |
    | CI | 11/20 | 20/20 |

    ```swift
    try await upload(file, retries: 3)
    ```
    Details are in [the notes](https://example.com/notes).
    """

    /// Marks cards as answered once the person replies, as the Mac does.
    static func answering(_ lines: [Wire.Line]) -> [Wire.Line] {
        lines.map { l in
            guard l.answered == false else { return l }
            var l = l
            l.answered = true
            return l
        }
    }

    private static var pending: [String: Task<Void, Never>] = [:]

    static func reply(to text: String, in chat: String, link: PhoneLink) {
        pending[chat]?.cancel()
        pending[chat] = Task { @MainActor in
            link.apply(.status(chat: chat, Wire.Status(busy: true, verb: "pondering")))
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
            link.apply(.status(chat: chat, Wire.Status(busy: false, verb: "")))
        }
    }

    static func cancel(_ chat: String) {
        pending[chat]?.cancel()
        pending[chat] = nil
        let link = PhoneLink.shared
        link.apply(.transcript(chat: chat, lines: (link.lines[chat] ?? []).filter { $0.kind != .step }))
    }
}
