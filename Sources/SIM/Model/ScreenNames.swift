import Foundation

/// Observable storage for per-chat screen names (session id to name), so
/// views listing buddies by screen name update as names arrive. Owned and
/// populated by `ScreenNames`.
@MainActor
@Observable
final class ScreenNameBook {
    static let shared = ScreenNameBook()
    /// Loaded from disk up front so the Buddy List never shows titles first.
    var names: [String: String] = ScreenNames.load()
}

/// Generates and persists a retro-style screen name for each chat (e.g.
/// "PackLeader77" for a chat about three dogs), derived from the chat's topic
/// by a one-shot model call.
///
/// Names live in `ScreenNameBook.shared` and persist to `screennames.json` in
/// Application Support/SIM. A generated name is assigned once and never
/// replaced; only the user's `rename` changes it. At most one request per
/// chat is in flight, and `backfill` names chats sequentially. Replies that
/// aren't valid screen names are discarded. Main-actor only.
@MainActor
enum ScreenNames {
    private static var names: [String: String] {
        get { book.names }
        set { book.names = newValue }
    }
    private static var book: ScreenNameBook { ScreenNameBook.shared }
    private static var asking: Set<String> = []
    private static var backfilling = false

    /// Names every listed chat that lacks a name, one request at a time.
    static func backfill(_ buddies: [(id: String, title: String)]) {
        guard !backfilling else { return }
        let todo = buddies.filter { names[$0.id] == nil && !$0.title.isEmpty }
        guard !todo.isEmpty else { return }
        backfilling = true
        Task {
            Log.info("screen names: naming \(todo.count) buddies")
            for b in todo where names[b.id] == nil {
                _ = await make(for: b.id, topic: b.title)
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

    /// A name for a chat that has no session id yet; `keep` saves it once
    /// the id arrives.
    static func generate(topic: String) async -> String? {
        guard let raw = await OneShot.ask(system: system, input: "Chat: \(topic.prefix(1200))") else { return nil }
        return valid(raw)
    }

    /// Replaces the chat's name with the user's choice; false if it isn't a valid screen name.
    static func rename(_ sessionId: String, to raw: String) -> Bool {
        guard let n = valid(raw) else { return false }
        names[sessionId] = n
        save()
        return true
    }

    private static func save() {
        if let d = try? JSONEncoder().encode(names) { try? d.write(to: url, options: .atomic) }
    }

    /// Saves the name unless the chat already has one.
    static func keep(_ name: String, for sessionId: String) {
        guard names[sessionId] == nil else { return }
        names[sessionId] = name
        save()
    }

    /// Makes and saves a name for the chat; nil if it already has one, a
    /// request is in flight, or the reply isn't a valid screen name.
    static func make(for sessionId: String, topic: String) async -> String? {
        guard names[sessionId] == nil, !asking.contains(sessionId) else { return nil }
        asking.insert(sessionId)
        defer { asking.remove(sessionId) }
        guard let raw = await OneShot.ask(system: system, input: "Chat: \(topic.prefix(1200))"),
              let n = valid(raw) else { return nil }
        names[sessionId] = n
        save()
        return n
    }

    /// The first line of `raw`, unquoted, if it is 3 to 16 ASCII letters,
    /// digits, or underscores starting with a letter.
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
    letters/digits/underscores only, starts with a letter, no real people's names. Reply with the screen \
    name only.
    """
}
