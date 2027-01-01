import Foundation

/// What the Mac and phone say to each other. The Mac is the host: it runs the
/// agents and sends the phone its buddies and chats; the phone sends back what
/// the person does. Everything is JSON, one message per frame.
public enum Wire {
    /// Bumped whenever the Mac and phone would stop understanding each other.
    /// The phone sends it in `hello`; the Mac answers with `Update.version`
    /// before anything else. Neither of those may ever change shape.
    public static let version = 1

    /// What to tell the person when the two sides speak different versions,
    /// or nil when they match.
    public static func versionProblem(mac: Int, phone: Int) -> String? {
        if mac == phone { return nil }
        return mac < phone ? "SIM on your Mac is out of date. Update it to use it with this iPhone."
            : "This app is out of date. Update SIM on your iPhone to use it with this Mac."
    }

    /// One buddy (a chat) as the phone shows it.
    public struct Buddy: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var screenName: String
        public var title: String
        public var group: String
        public var online: Bool
        public var busy: Bool
        /// How fast its busy motion runs; see `Pace`. Nil means normal.
        public var pace: Double?
        public var tint: String
        public var icon: String
        /// The model's label, like "Sonnet 5.5", or nil before the chat has said.
        public var model: String?
        /// The chat's own model alias, or nil for the default.
        public var modelOverride: String?
        /// The background pattern's icon; nil from Macs before it was sent, meaning `icon`.
        public var wall: String?
        /// Open in another app, like a terminal, so messages from here can't reach it.
        public var elsewhere: Bool?
        /// The `AgentInfo.id` of the agent the chat runs on; nil from Macs before there was a choice.
        public var agent: String?
        /// Its agent isn't signed in on the Mac, so the chat is read-only.
        public var signedOut: Bool?
        /// A buddy the person invited, rather than a chat they started.
        public var invited: Bool?

        public init(id: String, screenName: String, title: String, group: String, online: Bool, busy: Bool,
                    tint: String, icon: String, model: String? = nil, modelOverride: String? = nil,
                    pace: Double? = nil, wall: String? = nil, elsewhere: Bool? = nil,
                    agent: String? = nil, signedOut: Bool? = nil, invited: Bool? = nil) {
            self.invited = invited
            self.agent = agent
            self.signedOut = signedOut
            self.wall = wall
            self.elsewhere = elsewhere
            self.id = id
            self.pace = pace
            self.screenName = screenName
            self.title = title
            self.group = group
            self.online = online
            self.busy = busy
            self.tint = tint
            self.icon = icon
            self.model = model
            self.modelOverride = modelOverride
        }
    }

    /// One transcript line. Agent text is Markdown with any choices or split block taken out.
    public struct Line: Codable, Hashable, Identifiable, Sendable {
        public enum Kind: String, Codable, Sendable { case me, agent, system, step, error }
        public var id: String
        public var kind: Kind
        public var text: String
        public var choices: Choices?
        public var split: SplitOffer?
        /// The person has answered this line's choices or split offer.
        public var answered: Bool?

        public init(id: String, kind: Kind, text: String, choices: Choices? = nil, split: SplitOffer? = nil,
                    answered: Bool? = nil) {
            self.id = id
            self.kind = kind
            self.text = text
            self.choices = choices
            self.split = split
            self.answered = answered
        }
    }

    /// The person's own look, set in My Profile on the Mac.
    public struct Profile: Codable, Hashable, Sendable {
        public var name: String
        public var icon: String
        public var wallMotif: String
        public var wallColor: String
        /// The friendly first name for titles; older Macs leave it out.
        public var firstName: String?

        public init(name: String, icon: String, wallMotif: String, wallColor: String, firstName: String? = nil) {
            self.name = name
            self.icon = icon
            self.wallMotif = wallMotif
            self.wallColor = wallColor
            self.firstName = firstName
        }

        /// The name for titles ("Grey's Buddy List").
        public var titleName: String { firstName ?? name }

        /// The profile color: wallpaper, message box and screen name.
        public var tint: Tint { Tint.named(wallColor) ?? .sky }
    }

    /// A chat's live state.
    public struct Status: Codable, Hashable, Sendable {
        public var busy: Bool
        public var verb: String
        /// How fast busy motion runs; see `Pace`. Nil means normal.
        public var pace: Double?
        /// What each background helper or command is doing; nil when none run.
        public var helpers: [String]?
        /// Side helpers answering a message right now; nil when none.
        public var sideAnswers: Int?

        public init(busy: Bool, verb: String, pace: Double? = nil, helpers: [String]? = nil, sideAnswers: Int? = nil) {
            self.busy = busy
            self.verb = verb
            self.pace = pace
            self.helpers = helpers
            self.sideAnswers = sideAnswers
        }
    }

    /// A file sent from the phone with a message. `data` travels as base64.
    public struct Attachment: Codable, Hashable, Sendable {
        public var name: String
        public var data: Data

        public init(name: String, data: Data) {
            self.name = name
            self.data = data
        }

        /// The most one message's files may add up to. Base64 grows it by a third; two in a
        /// row still fit the relay's per-connection burst.
        public static let maxTotal = 10 << 20

        /// `name` without folders or a leading dot, safe to save under, or "file".
        public var safeName: String {
            let base = (name as NSString).lastPathComponent
                .replacingOccurrences(of: ":", with: "-")
                .replacingOccurrences(of: "/", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
            return base.isEmpty ? "file" : base
        }
    }

    /// Things a Mac understands beyond `version`, sent after it. A phone offers
    /// a feature only when its Mac listed it.
    public enum Feature {
        /// `Action.message`: files and a short shown text with a message.
        public static let attachments = "attachments"
        /// New chat, delete, groups, merge, styles, profile and default model.
        public static let manage = "manage"
        /// `Action.pushToken`: the Mac sends a push through the relay when a buddy is done.
        public static let push = "push"
        /// `Action.ping`: the Mac answers `Update.pong`, so the phone can tell it stopped responding.
        public static let ping = "ping"
    }

    /// App-wide settings the phone shows and can change.
    public struct Settings: Codable, Hashable, Sendable {
        /// Every group in Buddy List order, including empty ones.
        public var groups: [String]
        /// The default model's alias; nil or empty means the CLI's own default.
        public var defaultModel: String?
        /// What the default resolves to, like "Sonnet 5.5", when known.
        public var defaultModelLabel: String?
        /// The models the Mac's agent can run, in menu order.
        public var models: [AgentModel]?
        /// The agents the Mac drives, the one new chats start on first; nil from older Macs.
        public var agents: [AgentInfo]?
        /// YOLO Mode: buddies pick their own recommended option instead of asking; nil from older Macs.
        public var yolo: Bool?

        public init(groups: [String], defaultModel: String? = nil, defaultModelLabel: String? = nil,
                    models: [AgentModel]? = nil, agents: [AgentInfo]? = nil, yolo: Bool? = nil) {
            self.groups = groups
            self.yolo = yolo
            self.agents = agents
            self.models = models
            self.defaultModel = defaultModel
            self.defaultModelLabel = defaultModelLabel
        }
    }

    /// Mac to phone.
    public enum Update: Codable, Sendable {
        /// The Mac's `Wire.version`, sent first in answer to every hello.
        case version(Int)
        case profile(Profile)
        case buddies([Buddy])
        /// The whole transcript, sent when the phone opens a chat.
        case transcript(chat: String, lines: [Line])
        /// The chat's lines from `from` on, replacing what the phone had there
        /// (step lines can be cleared, so the tail is resent rather than appended).
        case tail(chat: String, from: Int, lines: [Line])
        case status(chat: String, Status)
        /// How much of the account's usage allowance is spent; phones that
        /// don't know this update skip it.
        case usage(UsageLimits)
        /// One agent's usage, by `AgentInfo.id`; phones that don't know this update skip it.
        case agentUsage(agent: String, limits: UsageLimits)
        /// What this Mac can do beyond `version`; see `Feature`. Phones that
        /// don't know this update skip it.
        case features([String])
        case settings(Settings)
        /// The chat a phone's `newChat` started, once it has an id.
        case opened(request: String, chat: String)
        /// Something the person asked for didn't work, or is under way ("Writing a summary…").
        /// `done` is false while it's still going.
        case notice(text: String, done: Bool)
        /// The answer to `Action.ping`.
        case pong
    }

    /// Phone to Mac.
    public enum Action: Codable, Sendable {
        /// `version` is the phone's `Wire.version`; nil from builds before it existed.
        case hello(device: String, version: Int?)
        case open(chat: String)
        case close(chat: String)
        case send(chat: String, text: String)
        /// A message that may carry files, and `shown`, the shorter text its line shows
        /// (like a long paste's placeholder). Only for a Mac listing `Feature.attachments`.
        case message(chat: String, text: String, shown: String?, files: [Attachment])
        case stop(chat: String)
        /// Nil goes back to the default model.
        case setModel(chat: String, alias: String?)
        case rename(chat: String, name: String)
        case move(chat: String, group: String)
        /// Starts the new chat a line's split offer suggested.
        case acceptSplit(chat: String, line: String)

        // The rest need `Feature.manage`.
        /// Starts a chat with a first message; the Mac answers `opened` with `request`.
        /// `agent` is an `AgentInfo.id`; nil means the Mac's pick.
        case newChat(request: String, text: String, shown: String?, files: [Attachment], group: String?, agent: String?)
        /// `summarize` first saves a summary to memory, when the agent keeps any; otherwise
        /// `permanently` picks between the Trash and gone for good.
        case delete(chat: String, summarize: Bool, permanently: Bool)
        case merge(keep: String, others: [String])
        /// Stops a chat open elsewhere (like a terminal) once it's idle and carries it on in SIM.
        case moveHere(chat: String)
        case addGroup(name: String)
        case renameGroup(old: String, new: String)
        case deleteGroup(name: String)
        /// Moves a group up (negative) or down in the Buddy List.
        case moveGroup(name: String, by: Int)
        /// Nil leaves that part as it is.
        case setStyle(chat: String, icon: String?, wall: String?, tint: String?)
        case setProfile(icon: String?, wallMotif: String?, wallColor: String?)
        /// Empty goes back to the CLI's own default.
        case setDefaultModel(alias: String)
        /// For a Mac whose settings include `yolo`.
        case setYolo(on: Bool)

        /// The phone's push token, for a Mac listing `Feature.push`; nil stops pushes.
        /// `sandbox` is true for development builds.
        case pushToken(token: String?, sandbox: Bool)
        /// Asks a Mac listing `Feature.ping` whether it's still responding.
        case ping
    }
}
