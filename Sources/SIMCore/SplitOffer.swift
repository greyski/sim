import Foundation

/// The agent's offer to move a separate goal into a new chat, as a fenced
/// `split` block with a `topic:` line and a `brief:` that may run over
/// several lines. `Choices.systemPrompt` teaches the agent the format.
public struct SplitOffer: Codable, Hashable, Sendable {
    public var topic: String
    /// What the new chat needs to carry on without this one.
    public var brief: String

    public init(topic: String, brief: String) {
        self.topic = topic
        self.brief = brief
    }

    public static let startOption = "Start New Chat"
    public static let keepOption = "Keep It Here"
    /// Sent when the person keeps the topic in this chat.
    public static let keepAnswer = "Keep it here."

    /// The offer as a question with two answers.
    public var question: Choices {
        Choices(question: "This sounds like its own goal: \(topic). Start a new chat?",
                options: [SplitOffer.startOption, SplitOffer.keepOption])
    }

    /// An unclosed block, or one missing its topic or brief, is left in the body as plain text.
    public static func split(_ text: String) -> (body: String, offer: SplitOffer?) {
        guard let start = text.range(of: "```split") else { return (text, nil) }
        let after = text[start.upperBound...]
        guard after.prefix(while: { $0 != "\n" }).allSatisfy(\.isWhitespace),
              let end = after.range(of: "```") else { return (text, nil) }
        var topic = "", brief: [String] = [], inBrief = false
        for raw in after[..<end.lowerBound].split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let value = field("topic", line) {
                topic = value
                inBrief = false
            } else if let value = field("brief", line) {
                brief = [value]
                inBrief = true
            } else if inBrief {
                brief.append(line)
            }
        }
        let summary = brief.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !topic.isEmpty, !summary.isEmpty else { return (text, nil) }
        let body = String(text[..<start.lowerBound]) + after[end.upperBound...]
        return (body.trimmingCharacters(in: .whitespacesAndNewlines), SplitOffer(topic: topic, brief: summary))
    }

    /// The value after `key:`, matched case-insensitively.
    private static func field(_ key: String, _ line: String) -> String? {
        guard line.lowercased().hasPrefix(key + ":") else { return nil }
        return line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
    }
}
