import Foundation

/// Steps back and forth through earlier messages, like a shell's Up and Down arrows.
/// Browsing starts from an empty draft and continues while the draft still shows the
/// recalled message unchanged, so typing never gets overwritten.
public struct InputHistory {
    public private(set) var entries: [String]
    private var index: Int?

    public init(_ entries: [String] = []) { self.entries = entries }

    /// Whether `older` and `newer` would act on this draft.
    public func browsing(_ draft: String) -> Bool {
        if let index, draft == entries[index] { return true }
        return draft.isEmpty
    }

    /// Clearing an edited recall starts over from the newest message.
    private mutating func settle(_ draft: String) {
        if let i = index, draft != entries[i] { index = nil }
    }

    /// The message before the one shown, or nil when there's nothing to recall.
    public mutating func older(draft: String) -> String? {
        settle(draft)
        guard browsing(draft), !entries.isEmpty else { return nil }
        let next = max((index ?? entries.count) - 1, 0)
        index = next
        return entries[next]
    }

    /// The message after the one shown; past the newest, an empty draft.
    public mutating func newer(draft: String) -> String? {
        settle(draft)
        guard let current = index, browsing(draft) else { return nil }
        if current + 1 < entries.count {
            index = current + 1
            return entries[current + 1]
        }
        index = nil
        return ""
    }
}

/// Case- and accent-insensitive search within text.
public enum TextSearch {
    public static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        var out: [Range<String.Index>] = []
        var from = text.startIndex
        while let r = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex) {
            out.append(r)
            from = r.upperBound
        }
        return out
    }

    public static func contains(_ query: String, in text: String) -> Bool {
        !query.isEmpty && text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
