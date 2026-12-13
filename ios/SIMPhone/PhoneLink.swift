import Foundation
import Observation
import SIMCore

/// The phone's view of the Mac: who's signed on, the buddies, and each chat's
/// lines and status. For now it plays back sample data; the real connection to
/// the Mac will feed it `Wire.Update`s and take its `Wire.Action`s.
@MainActor
@Observable
final class PhoneLink {
    static let shared = PhoneLink()

    private(set) var signedOn = false
    private(set) var profile = Wire.Profile(name: "Me", icon: "sunglasses", wallMotif: "sparkles", wallColor: "sky")
    private(set) var buddies: [Wire.Buddy] = []
    private(set) var lines: [String: [Wire.Line]] = [:]
    private(set) var status: [String: Wire.Status] = [:]

    func signOn(as name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { profile.name = n }
        apply(.profile(profile))
        apply(.buddies(Sample.buddies))
        signedOn = true
    }

    func signOff() {
        signedOn = false
        buddies = []
        lines = [:]
        status = [:]
    }

    func open(_ chat: String) {
        if lines[chat] == nil { apply(.transcript(chat: chat, lines: Sample.transcript(for: chat))) }
    }

    func send(_ text: String, to chat: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var l = lines[chat] ?? []
        l.append(Wire.Line(id: UUID().uuidString, kind: .me, text: t))
        apply(.tail(chat: chat, from: (lines[chat] ?? []).count, lines: [l.last!]))
        Sample.reply(to: t, in: chat, link: self)
    }

    func stop(_ chat: String) {
        apply(.status(chat: chat, Wire.Status(busy: false, verb: "", background: [])))
        Sample.cancel(chat)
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
        case .buddies(let b): buddies = b
        case .transcript(let chat, let l): lines[chat] = l
        case .tail(let chat, let from, let l):
            let kept = (lines[chat] ?? []).prefix(from)
            lines[chat] = Array(kept) + l
        case .status(let chat, let s):
            status[chat] = s
            if let i = buddies.firstIndex(where: { $0.id == chat }) { buddies[i].busy = s.busy }
        }
    }
}

/// Sample buddies and replies for building the screens before the Mac link exists.
@MainActor
enum Sample {
    static let buddies: [Wire.Buddy] = {
        let now = Date()
        func b(_ id: String, _ name: String, _ title: String, _ group: String, _ tint: String, _ wall: String,
               online: Bool = true, ago: Double) -> Wire.Buddy {
            Wire.Buddy(id: id, screenName: name, title: title, group: group, online: online, busy: false,
                       tint: tint, icon: IconCatalog.robot, wall: wall, lastActive: now - ago)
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
        return [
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
            let steps = ["Reading notes.md", "Checking the latest changes"]
            for s in steps {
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
        let kept = (link.lines[chat] ?? []).filter { $0.kind != .step }
        link.apply(.transcript(chat: chat, lines: kept))
    }
}
