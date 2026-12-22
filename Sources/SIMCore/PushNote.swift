import Foundation

/// What a "buddy is done" push carries, sealed by the Mac so the relay and the
/// push service only ever see ciphertext. The phone opens it to show the
/// buddy's name and to open its chat on tap.
public struct PushNote: Codable, Sendable, Equatable {
    public var chat: String
    public var name: String

    public init(chat: String, name: String) {
        self.chat = chat
        self.name = name
    }

    /// The line shown under the name.
    public var body: String { "\(name) is done." }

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
