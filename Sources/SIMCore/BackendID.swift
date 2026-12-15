import Foundation

/// Which agent a chat runs on, like "claude". Fixed when the chat starts.
public struct BackendID: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let claude = BackendID(rawValue: "claude")
}
