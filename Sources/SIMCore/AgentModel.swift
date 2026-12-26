import Foundation

/// A model family, by the CLI alias that always means its latest version.
public struct AgentModel: Codable, Hashable, Identifiable, Sendable {
    public let alias: String
    public let label: String
    public var id: String { alias }

    public init(alias: String, label: String) {
        self.alias = alias
        self.label = label
    }

    /// What Macs from before the model list ran, for phones talking to one.
    public static let fromOlderMacs = [
        AgentModel(alias: "fable", label: "Fable"),
        AgentModel(alias: "opus", label: "Opus"),
        AgentModel(alias: "sonnet", label: "Sonnet"),
        AgentModel(alias: "haiku", label: "Haiku"),
    ]
}
