import Foundation

/// What a "buddy is done" push carries, sealed by the Mac so the relay and the
/// push service only ever see ciphertext. The phone opens it to show the
/// buddy's name and to open its chat on tap.
public struct PushNote: Codable, Sendable, Equatable {
    public var chat: String
    public var name: String
    /// The buddy's icon id and `Tint` name, for its picture; nil from older Macs.
    public var icon: String?
    public var tint: String?
    /// The question the turn ended on, waiting for an answer; nil when it's just done.
    public var question: String?
    /// What a buddy's own report says, in place of "is done"; nil from older Macs.
    public var message: String?

    public init(chat: String, name: String, icon: String? = nil, tint: String? = nil, question: String? = nil,
                message: String? = nil) {
        self.question = question
        self.message = message
        self.chat = chat
        self.name = name
        self.icon = icon
        self.tint = tint
    }

    /// The line shown under the name.
    public var body: String { question.map { "Asks: \($0)" } ?? message ?? "\(name) is done." }

    /// The visible text before the phone opens it, and if it can't.
    public static let fallback = "A buddy is done."
}

extension RelayKeys {
    private static let pushContext = Data("push".utf8)

    /// Seals a note from the Mac, base64 for the relay's text notes.
    public func sealPush(_ note: PushNote) throws -> String {
        try seal(JSONEncoder().encode(note), from: .mac, context: Self.pushContext).base64EncodedString()
    }

    /// Opens a note the Mac sealed; nil if it's not one.
    public func openPush(_ sealed: String) -> PushNote? {
        guard let d = Data(base64Encoded: sealed),
              let plain = try? open(d, as: .phone, context: Self.pushContext) else { return nil }
        return try? JSONDecoder().decode(PushNote.self, from: plain)
    }
}
