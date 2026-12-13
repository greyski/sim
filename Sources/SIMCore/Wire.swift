import Foundation

/// What the Mac and phone say to each other. The Mac is the host: it runs the
/// agents and sends the phone its buddies and chats; the phone sends back what
/// the person does. Everything is JSON, one message per frame.
public enum Wire {
    /// One buddy (a chat) as the phone shows it.
    public struct Buddy: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var screenName: String
        public var title: String
        public var group: String
        public var online: Bool
        public var busy: Bool
        public var tint: String
        public var icon: String
        public var wall: String
        public var lastActive: Date

        public init(id: String, screenName: String, title: String, group: String, online: Bool, busy: Bool,
                    tint: String, icon: String, wall: String, lastActive: Date) {
            self.id = id
            self.screenName = screenName
            self.title = title
            self.group = group
            self.online = online
            self.busy = busy
            self.tint = tint
            self.icon = icon
            self.wall = wall
            self.lastActive = lastActive
        }
    }

    /// One transcript line.
    public struct Line: Codable, Hashable, Identifiable, Sendable {
        public enum Kind: String, Codable, Sendable { case me, agent, system, step, error }
        public var id: String
        public var kind: Kind
        public var text: String

        public init(id: String, kind: Kind, text: String) {
            self.id = id
            self.kind = kind
            self.text = text
        }
    }

    /// The person's own look, set in My Profile on the Mac.
    public struct Profile: Codable, Hashable, Sendable {
        public var name: String
        public var icon: String
        public var wallMotif: String
        public var wallColor: String

        public init(name: String, icon: String, wallMotif: String, wallColor: String) {
            self.name = name
            self.icon = icon
            self.wallMotif = wallMotif
            self.wallColor = wallColor
        }
    }

    /// A chat's live state.
    public struct Status: Codable, Hashable, Sendable {
        public var busy: Bool
        public var verb: String
        public var background: [String]

        public init(busy: Bool, verb: String, background: [String]) {
            self.busy = busy
            self.verb = verb
            self.background = background
        }
    }

    /// Mac to phone.
    public enum Update: Codable, Sendable {
        case profile(Profile)
        case buddies([Buddy])
        /// The whole transcript, sent when the phone opens a chat.
        case transcript(chat: String, lines: [Line])
        /// The chat's lines from `from` on, replacing what the phone had there
        /// (step lines can be cleared, so the tail is resent rather than appended).
        case tail(chat: String, from: Int, lines: [Line])
        case status(chat: String, Status)
    }

    /// Phone to Mac.
    public enum Action: Codable, Sendable {
        case hello(device: String)
        case open(chat: String)
        case close(chat: String)
        case send(chat: String, text: String)
        case stop(chat: String)
        case newChat(text: String)
    }
}
