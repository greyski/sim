import Foundation

/// Picks a buddy icon that fits a chat's title and screen name, from the hand-written
/// keywords in keywords.tsv (id, space-separated keywords). Runs locally in microseconds.
public enum IconTopics {
    /// Picks the best icon for `text`, or nil if nothing fits. Among near ties, icons in
    /// `avoiding` (already used by other buddies) give way to ones that aren't.
    public static func pick(for text: String, avoiding: Set<String> = []) -> String? {
        let ranked = table.rank(tokens(text))
        guard let best = ranked.first, best.score >= minScore else { return nil }
        let close = ranked.prefix { $0.score >= best.score * nearTie }
        return (close.first { !avoiding.contains($0.id) } ?? best).id
    }

    /// Scored icons, best first; for tests and tuning.
    public static func ranked(for text: String) -> [(id: String, score: Double)] {
        table.rank(tokens(text)).map { ($0.id, $0.score) }
    }

    /// One rare exact keyword scores about 7; a word shared by dozens of icons about 3.
    static let minScore = 2.5
    static let nearTie = 0.9

    /// Lowercase words, split at non-letters and CamelCase humps ("SIMSitter2000" is
    /// "sim sitter"), without stopwords or single letters.
    public static func tokens(_ text: String) -> [String] {
        let chars = Array(text.folding(options: .diacriticInsensitive, locale: nil))
        var out: [String] = []
        var cur = ""
        func flush() {
            let w = cur.lowercased()
            if w.count > 1, !stopwords.contains(w), !out.contains(w) { out.append(w) }
            cur = ""
        }
        for (i, c) in chars.enumerated() {
            guard c.isASCII, c.isLetter else { flush(); continue }
            if c.isUppercase, let last = cur.last {
                let nextLower = i + 1 < chars.count && chars[i + 1].isLowercase
                if last.isLowercase || (last.isUppercase && nextLower) { flush() }
            }
            cur.append(c)
        }
        flush()
        return out
    }

    /// Base forms worth trying for a word, with how much each counts: plurals fully,
    /// "-ing" and "-ed" nearly, "-er" less ("leader" isn't about leading).
    /// "debugging" gives "debugg", "debugge" and "debug".
    public static func stems(_ w: String) -> [(stem: String, weight: Double)] {
        var out: [(stem: String, weight: Double)] = []
        func add(_ s: Substring, _ weight: Double) {
            guard s.count >= 3 else { return }
            let s = String(s)
            out.append((s, weight))
            out.append((s + "e", weight))
            // Undo a doubled final consonant ("shopp" to "shop").
            if let a = s.last, s.dropLast().last == a, !"aeiouls".contains(a) { out.append((String(s.dropLast()), weight)) }
        }
        if w.hasSuffix("ies") { out.append((w.dropLast(3) + "y", 1)) }
        if w.hasSuffix("s"), !w.hasSuffix("ss") {
            out.append((String(w.dropLast()), 1))
            if w.hasSuffix("es") { out.append((String(w.dropLast(2)), 1)) }
        }
        let singular = w.hasSuffix("s") && !w.hasSuffix("ss") ? w.dropLast() : Substring(w)
        for (suffix, weight) in [("ing", 0.9), ("ed", 0.9), ("er", 0.6)] where singular.hasSuffix(suffix) {
            add(singular.dropLast(suffix.count), weight)
        }
        return out.filter { $0.stem != w }
    }

    private static let stopwords: Set<String> = Set("""
    a about after again all also am an and any are as at be been before being but by can could \
    did do does doing done for from get gets getting go going got had has have having he her here \
    him his how if in into is it its just let lets like me more most my new no not now of off on \
    one only or our out over re really so some such than that the their them then there these they \
    this those to too up us very was we were what when where which while who why will with won \
    would yes yet you your ll ve isn don doesn didn wasn aren can cannot couldn shouldn wouldn \
    chat buddy session thing stuff way help please thanks hi hello hey ok okay jr inc xx xo \
    vs via etc per part try use using used make making made need needs want wants style based \
    best top practice practices small large big little man guy dude kid life two three four five \
    six seven eight nine ten
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Colors describe more than they define ("Orange Theory-style home gym").
    private static let colors: Set<String> = [
        "red", "orange", "yellow", "green", "blue", "purple", "pink", "brown", "black", "white", "gray", "grey",
    ]

    private static let table = Table()

    /// The keyword trie plus per-keyword icon lists, built once from keywords.tsv.
    private final class Table: Sendable {
        struct Node {
            var children: [UInt8: Int32] = [:]
            var keyword: Int32 = -1
        }
        struct Hit { let icon: Int; let score: Double }

        let nodes: [Node]
        let keywordIcons: [[Int]]       // keyword index to icon indexes
        let idf: [Double]
        let icons: [(id: String, order: Int, face: Bool, nameWords: Set<Int>)]

        init() {
            let catalog = IconCatalog.entries
            let order = Dictionary(catalog.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            let groups = Dictionary(catalog.map { ($0.id, $0.group) }, uniquingKeysWith: { a, _ in a })
            let names = Dictionary(catalog.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            var text = ""
            if let f = IconCatalog.folder {
                text = (try? String(contentsOf: f.appendingPathComponent("keywords.tsv"), encoding: .utf8)) ?? ""
            }
            var nodes = [Node()]
            var keywordIndex: [String: Int] = [:]
            var keywordIcons: [[Int]] = []
            var icons: [(id: String, order: Int, face: Bool, nameWords: Set<Int>)] = []

            func insert(_ word: String) -> Int {
                if let k = keywordIndex[word] { return k }
                var n = 0
                for b in word.utf8 {
                    if let next = nodes[n].children[b] { n = Int(next); continue }
                    nodes.append(Node())
                    nodes[n].children[b] = Int32(nodes.count - 1)
                    n = nodes.count - 1
                }
                let k = keywordIcons.count
                nodes[n].keyword = Int32(k)
                keywordIndex[word] = k
                keywordIcons.append([])
                return k
            }

            for line in text.split(whereSeparator: \.isNewline) {
                let p = line.split(separator: "\t", maxSplits: 1)
                guard p.count == 2, let o = order[String(p[0])] else { continue }
                let id = String(p[0])
                let i = icons.count
                for w in Set(p[1].split(separator: " ").map(String.init)) { keywordIcons[insert(w)].append(i) }
                let nameWords = (names[id] ?? "").lowercased().split { !$0.isLetter }.compactMap { keywordIndex[String($0)] }
                let face = groups[id] == "Smileys & Emotion" || groups[id] == "People & Body"
                icons.append((id, o, face, Set(nameWords)))
            }
            let n = Double(max(icons.count, 1))
            self.nodes = nodes
            self.keywordIcons = keywordIcons
            self.idf = keywordIcons.map { log(1 + n / Double(max($0.count, 1))) }
            self.icons = icons
        }

        func lookup(_ w: String) -> Int? {
            var n = 0
            for b in w.utf8 {
                guard let next = nodes[n].children[b] else { return nil }
                n = Int(next)
            }
            return nodes[n].keyword >= 0 ? Int(nodes[n].keyword) : nil
        }

        /// The longest keyword of four or more letters that starts `w` and covers at
        /// least half of it ("photography" finds "photo").
        func longestPrefix(_ w: String) -> Int? {
            var n = 0, depth = 0, found: Int?
            for b in w.utf8 {
                guard let next = nodes[n].children[b] else { break }
                n = Int(next)
                depth += 1
                if nodes[n].keyword >= 0, depth >= 4, depth * 2 >= w.utf8.count, depth < w.utf8.count {
                    found = Int(nodes[n].keyword)
                }
            }
            return found
        }

        /// Exact keywords and plurals count fully, other stems less, prefixes half; a keyword that's
        /// in the icon's own name counts a quarter more, and colors count half. Each word scores an icon once,
        /// and so does each keyword ("crank" and "cranks").
        func rank(_ words: [String]) -> [(id: String, score: Double)] {
            var pairs: [Int: Double] = [:]      // icon and keyword, best score
            for w in words {
                var matches: [(keyword: Int, weight: Double)] = []
                let full = IconTopics.colors.contains(w) ? 0.5 : 1
                if let k = lookup(w) { matches.append((k, full)) }
                for s in IconTopics.stems(w) {
                    if let k = lookup(s.stem), !matches.contains(where: { $0.keyword == k }) { matches.append((k, full * s.weight)) }
                }
                if matches.isEmpty, let k = longestPrefix(w) { matches.append((k, full * 0.5)) }
                var best: [Int: (score: Double, keyword: Int)] = [:]
                for m in matches {
                    for i in keywordIcons[m.keyword] {
                        let s = m.weight * idf[m.keyword] * (icons[i].nameWords.contains(m.keyword) ? 1.25 : 1)
                        if s > best[i]?.score ?? 0 { best[i] = (s, m.keyword) }
                    }
                }
                for (i, b) in best {
                    let key = i * idf.count + b.keyword
                    pairs[key] = max(pairs[key] ?? 0, b.score)
                }
            }
            var scores: [Int: Double] = [:]
            for (key, s) in pairs { scores[key / idf.count, default: 0] += s }
            return scores.sorted { a, b in
                if a.value != b.value { return a.value > b.value }
                let x = icons[a.key], y = icons[b.key]
                if x.face != y.face { return !x.face }
                return x.order < y.order
            }.map { (icons[$0.key].id, $0.value) }
        }
    }
}
