import Foundation

/// A multiple-choice question the agent ends a message with, encoded as a
/// fenced `choices` block: question lines, then `- ` or `* ` option lines.
/// A block opened with ```` ```choices multiple ```` lets the person tick any
/// number of options and send them together.
///
/// `systemPrompt` teaches the agent the format; `split` extracts the block
/// from a reply for display as clickable options; `answer` is the text sent
/// when an option is clicked. A block with no options is left as plain text.
struct Choices: Equatable {
    var question: String
    var options: [String]
    var multiple = false

    /// Instructions appended to the agent's system prompt.
    static let systemPrompt = """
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
    A message the person sends while you're working interrupts you, like a buddy messaging \
    mid-conversation: reply to it, then immediately pick the earlier work back up, adjusted \
    for what they said, without asking whether to continue. Stop only if the message asks \
    you to stop or change course. When that interrupt cuts off a tool call, the tool result \
    may say the call was rejected and to stop and wait: in SIM that only means a message \
    arrived. Check what the interrupted command already did, since it may have partly run, \
    then carry on. \
    In SIM every chat is a buddy with a screen name, and each chat's session is named after \
    its screen name. When the person mentions another buddy by screen name, that's the session \
    name to use with ListAgents and SendMessage. Only chats open in SIM are running; if a \
    buddy isn't listed, ask the person to open it from the Buddy List. Background helpers you started keep running through \
    that; stop one (TaskStop) only when the person asks you to cancel it.
    """

    /// Splits a message into its text and a trailing choices block, if any.
    static func split(_ text: String) -> (body: String, choices: Choices?) {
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

    /// The text sent back when an option is clicked.
    static func answer(_ option: String) -> String {
        option.replacingOccurrences(of: " (Recommended)", with: "")
    }

    /// The text sent back for ticked options, in the order they're listed.
    func answer(picks: Set<String>) -> String {
        options.filter(picks.contains).map(Choices.answer).joined(separator: ", ")
    }
}
