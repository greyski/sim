import Foundation

/// Moves a separate goal out of a chat: a new chat in the same group starts
/// with the agent's brief and the message that set it off, and the old chat
/// is told where it went.
@MainActor
enum TopicSplit {
    nonisolated static let marker = "[SIM split]"

    /// Offers being accepted, so a second click while the new chat is named does nothing.
    private static var accepting: Set<UUID> = []

    /// Handles a pick on the offer card in `line`.
    static func answer(_ option: String, offer: SplitOffer, line: ChatLine, in chat: Chat) {
        if option == SplitOffer.startOption { accept(offer, line: line, in: chat) }
        else { chat.send(SplitOffer.keepAnswer) }
    }

    /// Returns the new chat, or nil if this offer is already being accepted.
    @discardableResult
    static func accept(_ offer: SplitOffer, line: ChatLine, in chat: Chat) -> Chat? {
        guard accepting.insert(line.id).inserted else { return nil }
        let from = chat.screenName
        let trigger = chat.lines.prefix { $0.id != line.id }.last { $0.kind == .me }.map { MessageHTML.plain($0.text) }
        let next = Handoff.newChat(brief(offer, from: from, trigger: trigger),
                                   topic: "\(offer.topic)\n\(offer.brief)",
                                   group: chat.sessionId.map { AppState.shared.groups.group(of: $0) },
                                   agent: chat.agent.id)
        Task {
            // The note names the new buddy, so it waits for the screen name.
            _ = await Handoff.wait(seconds: 10, until: { !next.naming })
            let name = next.screenName == Chat.defaultScreenName ? "a new chat" : next.screenName
            let note = moved(offer.topic, to: name)
            chat.send(note, display: Handoff.shown(note))
            accepting.remove(line.id)
        }
        return next
    }

    /// The new chat's first message.
    nonisolated static func brief(_ offer: SplitOffer, from: String, trigger: String?) -> String {
        var body = "The person moved this goal here from their chat with \(from), so this chat is about it alone. "
            + "Brief from that chat:\n\(offer.brief)"
        if let trigger { body += "\n\nTheir message:\n\(trigger)" }
        return Handoff.message(marker, shown: "Moved here from \(from): \(offer.topic)", body: body)
    }

    /// Tells the old chat the topic left.
    nonisolated static func moved(_ topic: String, to name: String) -> String {
        Handoff.message(marker, shown: "Moved \(topic) to \(name).",
                        body: "The person took that goal to its own chat. Leave it to that chat, and reply in a few words.")
    }
}
