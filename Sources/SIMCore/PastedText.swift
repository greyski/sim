import Foundation

/// Long pasted text stands in the message box as a short placeholder, such as
/// "[Pasted text #1 +42 lines]", and is put back in full when the message is sent.
/// A placeholder that's edited or deleted no longer stands for anything.
public struct PastedText: Equatable, Sendable {
    /// Pastes with at least this many lines, or this many characters, are shortened.
    public static let minLines = 3
    public static let minCharacters = 800

    private var blocks: [(token: String, text: String)] = []

    public init() {}

    public static func == (a: PastedText, b: PastedText) -> Bool {
        a.blocks.map(\.token) == b.blocks.map(\.token) && a.blocks.map(\.text) == b.blocks.map(\.text)
    }

    public var isEmpty: Bool { blocks.isEmpty }

    public static func lineCount(_ text: String) -> Int {
        var t = Substring(text)
        while t.last == "\n" || t.last == "\r" { t = t.dropLast() }
        return t.isEmpty ? 0 : t.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
    }

    public static func isLong(_ text: String) -> Bool {
        lineCount(text) >= minLines || text.count >= minCharacters
    }

    /// Keeps `text` and returns the placeholder to show in its place.
    public mutating func placeholder(for text: String) -> String {
        let lines = Self.lineCount(text)
        let size = lines > 1 ? "+\(lines) lines" : "\(text.count) characters"
        let token = "[Pasted text #\(blocks.count + 1) \(size)]"
        blocks.append((token, text))
        return token
    }

    /// `message` with each placeholder replaced by its text, passed through
    /// `escape` first (for a message written in HTML, say).
    public func expand(_ message: String, escape: (String) -> String = { $0 }) -> String {
        blocks.reduce(message) { out, b in out.replacingOccurrences(of: b.token, with: escape(b.text)) }
    }
}
