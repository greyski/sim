import Foundation

/// Observable store of screen names by session id, so views update as names arrive.
@MainActor
@Observable
final class ScreenNameBook {
    static let shared = ScreenNameBook()
    /// Loaded up front so the Buddy List never flashes titles first.
    var names: [String: String] = ScreenNames.load()
}

/// Generates a retro screen name for each chat from its topic. A name is
/// assigned once; only `rename` changes it.
@MainActor
enum ScreenNames {
    /// A new screen name and the emoji the model picked to go with it, if any.
    struct Named: Equatable {
        let name: String
        let emoji: String?
    }

    private static var names: [String: String] {
        get { book.names }
        set { book.names = newValue }
    }
    private static var book: ScreenNameBook { ScreenNameBook.shared }
    private static var asking: Set<String> = []
    private static var backfilling = false

    /// One request at a time.
    static func backfill(_ buddies: [(id: String, title: String)]) {
        guard !backfilling else { return }
        let todo = buddies.filter { names[$0.id] == nil && !$0.title.isEmpty }
        guard !todo.isEmpty else { return }
        backfilling = true
        Task {
            Log.info("screen names: naming \(todo.count) buddies")
            for b in todo where names[b.id] == nil {
                if let n = await make(for: b.id, topic: b.title) {
                    BuddyIcons.autoPick(for: b.id, emoji: n.emoji, title: b.title, name: n.name)
                }
            }
            backfilling = false
        }
    }

    private static let url = Paths.appSupport.appendingPathComponent("screennames.json")

    fileprivate static func load() -> [String: String] {
        guard let d = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return m
    }

    static func name(for sessionId: String?) -> String? { sessionId.flatMap { names[$0] } }

    /// For a chat with no session id yet; `keep` saves it once the id arrives.
    static func generate(topic: String) async -> Named? {
        guard let raw = await OneShot.ask(system: system, input: "Chat: \(topic.prefix(1200))") else { return nil }
        return parse(raw)
    }

    /// False if `raw` isn't a valid screen name.
    static func rename(_ sessionId: String, to raw: String) -> Bool {
        guard let n = valid(raw) else { return false }
        names[sessionId] = n
        save()
        return true
    }

    private static func save() {
        if let d = try? JSONEncoder().encode(names) { try? d.write(to: url, options: .atomic) }
    }

    /// No-op if the chat already has a name.
    static func keep(_ name: String, for sessionId: String) {
        guard names[sessionId] == nil else { return }
        names[sessionId] = name
        save()
    }

    /// Nil if the chat already has a name or a request is in flight.
    static func make(for sessionId: String, topic: String) async -> Named? {
        guard names[sessionId] == nil, !asking.contains(sessionId) else { return nil }
        asking.insert(sessionId)
        defer { asking.remove(sessionId) }
        guard let raw = await OneShot.ask(system: system, input: "Chat: \(topic.prefix(1200))"),
              let n = parse(raw) else { return nil }
        names[sessionId] = n.name
        save()
        return n
    }

    /// The reply's screen name (line 1) and emoji (line 2). Tolerates the emoji
    /// landing on line 1 after the name.
    nonisolated static func parse(_ raw: String) -> Named? {
        let lines = raw.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first else { return nil }
        let isEmoji: (Character) -> Bool = { c in
            c.unicodeScalars.contains { $0.properties.isEmojiPresentation }
                || (c.unicodeScalars.first?.properties.isEmoji == true && c.unicodeScalars.contains { $0.value == 0xFE0F })
        }
        guard let name = valid(String(first.filter { !isEmoji($0) })) else { return nil }
        let emoji = (lines.dropFirst().first?.first(where: isEmoji) ?? first.first(where: isEmoji)).map(String.init)
        return Named(name: name, emoji: emoji)
    }

    /// The first line, unquoted, if it's 3 to 16 ASCII letters, digits or
    /// underscores starting with a letter.
    nonisolated static func valid(_ raw: String) -> String? {
        let n = (raw.split(whereSeparator: \.isNewline).first.map(String.init) ?? raw)
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`.“”"))
        guard (3...16).contains(n.count), let f = n.first, f.isASCII, f.isLetter,
              n.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return nil }
        return n
    }

    private static let system = """
    You invent a late-1990s instant-messenger screen name for an AI buddy, based on what a chat is about. \
    The name is a CHARACTER or NICKNAME someone in that chat would have, a pun or role, NOT a summary of \
    the title. Never just mash the title's words together. Late-90s flavor: CamelCase, often a short \
    suffix (like 2000, 4Life, 2k, 777, 13, Jr, Inc) and sometimes xX..Xx, but vary it: often no number, and \
    rarely 99. Examples: leaky kitchen sink -> DripDoctor; fantasy football draft -> xXDraftKingXx; tax \
    forms -> TaxMan4Life; SwiftUI app -> SwiftKid2000; three small dogs -> PackLeader77; buying a truck -> \
    HaggleHog; a recipe for pie -> CrustAndFound; a resume -> HireMeHarry. Rules: 4 to 16 characters total, \
    letters/digits/underscores only, starts with a letter, no real people's names. Then pick ONE emoji to \
    be that character's buddy icon: prefer an object, animal, food, plant, vehicle or activity that fits \
    the character or topic over a smiley face (HaggleHog -> 🛻, DripDoctor -> 🔧, CrustAndFound -> 🥧); no \
    flags or skin tones. Reply with exactly two lines: the screen name, then the emoji.
    """
}
