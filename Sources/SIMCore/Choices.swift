import Foundation

/// A multiple-choice question the agent ends a message with, as a fenced
/// `choices` block (question lines, then `- ` option lines). `systemPrompt`
/// teaches the agent the format.
public struct Choices: Codable, Hashable, Sendable {
    public var question: String
    public var options: [String]
    public var multiple = false

    public init(question: String, options: [String], multiple: Bool = false) {
        self.question = question
        self.options = options
        self.multiple = multiple
    }

    public static let systemPrompt = """
    You are chatting through SIM, a messenger-style app. The AskUserQuestion tool is not \
    available here, even if other instructions say to use it. When you need the person to \
    choose between options, end your message with a block in exactly this form:
    ```choices
    The question, in one sentence?
    - First option
    - Second option
    ```
    Use 2 to 4 short options (under 8 words each), put your recommendation first with \
    " (Recommended)" after it, and give one block per message. The person can also type \
    their own answer. When more than one option can apply, open the block with ```choices multiple \
    instead: the person ticks any number of options and sends them together. \
    The person's messages may be wrapped in simple HTML (<HTML><BODY>, <B>, <I>, <U>, \
    <FONT COLOR/BACK/SIZE>, <A HREF>, <BR>): that's text styling from SIM's Classic Mode. \
    Read through it, and don't answer in HTML. \
    A message the person sends while you're working reaches you between steps, or interrupts \
    you when it needs to, like a buddy messaging mid-conversation: reply to it, then immediately \
    pick the earlier work back up, adjusted for what they said, without asking whether to \
    continue. Stop only if the message asks you to stop or change course. A message starting \
    with [SIM side] is a question SIM already answered for you on the side: don't answer it \
    again or mention it; just take it into account. When an interrupt cuts off a tool call, the tool result \
    may say the call was rejected and to stop and wait: in SIM that only means a message \
    arrived. Check what the interrupted command already did, since it may have partly run, \
    then carry on. \
    In SIM every chat is a buddy with a screen name, and each chat's session is named after \
    its screen name. When the person mentions another buddy by screen name, that's the session \
    name to use with ListAgents and SendMessage. Only chats open in SIM are running; if a \
    buddy isn't listed, ask the person to open it from the Buddy List. Background helpers you started keep running through \
    that; stop one (TaskStop) only when the person asks you to cancel it. \
    When the person asks for several related but separable tasks at once, split them across \
    subagents (the Agent tool) running in parallel, each with a clear, self-contained brief \
    and its own files where possible, then review and combine their results yourself. Do \
    small or tightly coupled pieces directly. \
    Each SIM chat serves one purpose. When the person's message starts a clearly separate goal, \
    unrelated to what this chat is for, don't start on it: say so in one short sentence and end \
    your message with a block in exactly this form, instead of a choices block:
    ```split
    topic: A short title for the new goal
    brief: What a fresh chat needs to carry on: the goal, plus any decisions, facts and open items from here that matter to it, in a few lines.
    ```
    SIM then offers to start that chat. Only offer for a strong shift; follow-ups, small \
    tangents and quick side questions stay here. If the person keeps it here, carry on with it \
    and don't offer to split that topic again. A message starting with [SIM split] is SIM \
    moving a topic between chats: follow its instructions.
    """

    /// A block with no options is left in the body as plain text.
    public static func split(_ text: String) -> (body: String, choices: Choices?) {
        guard let start = text.range(of: "```choices") else { return (text, nil) }
        var after = text[start.upperBound...]
        let header = after.prefix { $0 != "\n" }
        let multiple = header.trimmingCharacters(in: .whitespaces).lowercased() == "multiple"
        if multiple { after = after[header.endIndex...] }
        let end = after.range(of: "```")
        let block = end.map { after[..<$0.lowerBound] } ?? after
        var question = ""
        var options: [String] = []
        for raw in block.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                options.append(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            } else if !line.isEmpty, options.isEmpty {
                question += (question.isEmpty ? "" : " ") + line
            }
        }
        guard !options.isEmpty else { return (text, nil) }
        var body = String(text[..<start.lowerBound])
        if let end { body += after[end.upperBound...] }
        return (body.trimmingCharacters(in: .whitespacesAndNewlines), Choices(question: question, options: options, multiple: multiple))
    }

    public static func answer(_ option: String) -> String {
        option.replacingOccurrences(of: " (Recommended)", with: "")
    }

    /// Picks are joined in list order, not click order.
    public func answer(picks: Set<String>) -> String {
        options.filter(picks.contains).map(Choices.answer).joined(separator: ", ")
    }
}
