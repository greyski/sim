import SwiftUI

/// The content of one IM window: a conversation with the agent.
///
/// Owns the window's `Chat` and splits it into a transcript and a composer so
/// each re-renders only for the state it reads: typing touches the composer,
/// new lines touch the transcript. The whole window is tinted with the buddy's
/// color, or drawn in the beige/white Classic palette when Classic Mode is on.
/// The chat loads its history when the view appears and closes when it
/// disappears.
struct IMView: View {
    @State private var chat: Chat

    init(ref: IMRef) { _chat = State(initialValue: Chat(ref: ref)) }
    init(chat: Chat) { _chat = State(initialValue: chat) }

    var body: some View {
        let classic = Classic.shared.on
        VStack(spacing: 6) {
            TranscriptView(chat: chat)
                .background(classic ? Classic.white : .clear)
                .overlay { if classic { Rectangle().strokeBorder(Classic.boxBorder, lineWidth: 1) } }
            ComposerView(chat: chat)
                .padding([.horizontal, .bottom], classic ? 0 : 6)
        }
        .padding(classic ? 6 : 0)
        .background(classic ? Classic.beige : chat.tint.body)
        .tint(classic ? Classic.selection : chat.tint.color)
        .frame(minWidth: 380, idealWidth: 560, minHeight: 360, idealHeight: 560)
        .modifier(IMTitle(chat: chat))
        .onChange(of: chat.sessionId.flatMap { ScreenNameBook.shared.names[$0] }) { _, n in
            if let n { chat.screenName = n }
        }
        .background(WindowChrome(kind: .im(chat.tint), classic: classic) { chat.attach($0) })
        .task {
            await chat.load()
            chat.connect()
        }
        .onDisappear { chat.close() }
    }
}

/// Sets the IM window's title in the classic form, "you : buddy - Instant Message".
///
/// IM windows are plain `NSWindow`s that `navigationTitle` doesn't reach, so
/// the title is written to the window directly. Kept separate from the
/// transcript so a screen name change re-renders only this modifier.
struct IMTitle: ViewModifier {
    let chat: Chat
    func body(content: Content) -> some View {
        let text = IMTitle.text(chat)
        content.onChange(of: text, initial: true) { chat.window?.title = text }
    }
    @MainActor static func text(_ chat: Chat) -> String {
        "\(NSUserName()) : \(chat.screenName) - Instant Message"
    }
}

/// The scrolling transcript of a chat.
///
/// Reads `lines` and `answered` only; `busy` is read by `TypingRow` and
/// `ChoiceCard`, so a reply starting or ending doesn't rebuild every line.
/// Long histories open on their newest page and reveal earlier lines on
/// request. While a new chat's buddy is being named, only the user's own
/// lines are shown.
///
/// The stack is deliberately not lazy and there is no
/// `defaultScrollAnchor(.bottom)`: estimated row heights and bottom anchoring
/// both misplace the scroll position on resize. Instead the view scrolls to
/// the end explicitly on appear, on resize (attachments or a taller composer),
/// on new lines, and on every send.
private struct TranscriptView: View {
    let chat: Chat
    /// How many of the newest lines are on screen.
    @State private var shown = TranscriptView.page

    static let page = 80

    var body: some View {
        let all = chat.naming ? chat.lines.filter { $0.kind == .me } : chat.lines
        let start = max(0, all.count - shown)
        ScrollViewReader { proxy in
            FadingScrollView(fade: Classic.shared.on ? nil : chat.tint.body) {
                VStack(alignment: .leading, spacing: 8) {
                    if chat.loading {
                        Text("Loading history…").font(.callout).foregroundStyle(.secondary)
                    }
                    if start > 0 {
                        Button("Show earlier messages (\(start))") {
                            let anchor = all[start].id
                            shown += 200
                            Task { proxy.scrollTo(anchor, anchor: .top) }
                        }
                        .buttonStyle(.link)
                        .font(.callout)
                        .frame(maxWidth: .infinity)
                    }
                    ForEach(all[start...]) { line in
                        LineView(line: line,
                                 answered: chat.answered.contains(line.id),
                                 chat: chat)
                            .id(line.id)
                    }
                    TypingRow(chat: chat) { TranscriptView.scrollToEnd(proxy) }
                    HelpersRow(chat: chat) { TranscriptView.scrollToEnd(proxy) }
                    // Bottom margin inside the stack so scrolling to it shows
                    // the last row in full; 8 + 8 spacing = 16pt.
                    Color.clear.frame(height: 8).id(TranscriptView.end)
                }
                .padding([.horizontal, .top], 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.openURL, OpenURLAction { LinkOpener.open($0) })
            }
            .onAppear { TranscriptView.scrollToEnd(proxy) }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                TranscriptView.scrollToEnd(proxy)
            }
            .onChange(of: chat.lines.count) { TranscriptView.scrollToEnd(proxy) }
            .onChange(of: chat.sent) { TranscriptView.scrollToEnd(proxy) }
        }
    }

    static let end = "end"

    /// Scrolls after the current update, once new rows have been laid out.
    static func scrollToEnd(_ proxy: ScrollViewProxy) {
        Task { @MainActor in proxy.scrollTo(TranscriptView.end, anchor: .bottom) }
    }
}

/// The "<buddy> is <verb>..." status line shown while a reply is in progress.
///
/// The ellipsis cycles through one to three dots; unfilled dots are drawn
/// clear so the line keeps a constant width. This is the transcript's main
/// reader of `busy`, so a reply starting or ending redraws just this row. It
/// requests a scroll to the bottom when it appears or disappears.
private struct TypingRow: View {
    let chat: Chat
    let scroll: () -> Void

    var body: some View {
        if chat.busy {
            ActivityText(chat.naming ? "Your buddy is signing on" : "\(chat.screenName) is \(chat.verb.lowercased())")
            .onAppear(perform: scroll)
            .onDisappear(perform: scroll)
        }
    }
}

/// "ChatWizard_Ghost has 2 helpers running" while background helpers work;
/// hovering lists what each is doing.
private struct HelpersRow: View {
    let chat: Chat
    let scroll: () -> Void

    var body: some View {
        let n = chat.helpers.count
        if n > 0 {
            ActivityText("\(chat.screenName) has \(n) helper\(n == 1 ? "" : "s") running")
                .help(chat.helpers.joined(separator: "\n"))
                .onAppear(perform: scroll)
                .onDisappear(perform: scroll)
        }
    }
}

/// A bold status line for work in progress, ending in dots that fill in and
/// start over (. .. ...). Unfilled dots are drawn clear so the width holds.
private struct ActivityText: View {
    let base: String
    init(_ base: String) { self.base = base }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.45)) { ctx in
            let n = Int(ctx.date.timeIntervalSinceReferenceDate / 0.45) % 3 + 1
            Text(base) + Text(String(repeating: ".", count: n))
                + Text(String(repeating: ".", count: 3 - n)).foregroundStyle(.clear)
        }
        .font(.callout.weight(.bold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

/// The bottom of an IM window: pending attachments, the Classic formatting
/// bar, the message box, and the attach and send/stop buttons.
///
/// While the agent is replying the send button becomes Stop, unless there is a
/// draft: sending it interrupts the reply so the agent answers it first, or,
/// while background helpers run, joins the reply without stopping them. When the
/// session is open elsewhere the composer is read-only. Sending `/mcp`
/// opens the Connections window. In Classic Mode a
/// formatted message is sent as simple HTML; otherwise the plain draft is
/// sent.
private struct ComposerView: View {
    let chat: Chat
    @State private var draft = ""
    @State private var textHeight: CGFloat = 17
    @State private var files: [URL] = []
    @State private var fmt = FormatController()

    /// The session is active in another process, so this window is read-only.
    /// Reads only this chat's presence, not the app-wide set.
    private var live: Bool {
        guard let sid = chat.sessionId else { return false }
        return AppState.shared.presence(sid).elsewhere
    }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty
    }

    private var canSend: Bool {
        !live &&
            (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty)
    }

    var body: some View {
        let _ = fmt.chatKey = { [chat] in chat.sessionId }
        VStack(alignment: .leading, spacing: 6) {
            if !files.isEmpty { attachments }
            if Classic.shared.on { FormatBar(fmt: fmt, enabled: !live).padding(.horizontal, 2) }
            HStack(alignment: .bottom, spacing: 8) {
                ComposerText(text: $draft, height: $textHeight,
                             placeholder: live ? "Running in another window. Quit it there to chat here." : "Message \(chat.screenName)",
                             enabled: !live,
                             cursor: chat.tint.nsAccent,
                             rich: Classic.shared.on,
                             format: fmt,
                             onSubmit: send,
                             onFiles: add)
                    .frame(height: textHeight)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: Classic.shared.on ? 2 : 18)
                        .fill(Classic.shared.on ? Classic.white : chat.tint.surface))
                    .overlay(RoundedRectangle(cornerRadius: Classic.shared.on ? 2 : 18)
                        .strokeBorder(Classic.shared.on ? Classic.boxBorder : chat.tint.border))

                Button(action: pick) {
                    ActionIcon(name: "attach", fallback: "paperclip", size: 36)
                }
                .buttonStyle(.plain)
                .foregroundStyle(live ? Color.secondary.opacity(0.4) : chat.tint.color)
                .disabled(live)
                .help("Attach Files…")

                Group {
                    if chat.busy && !hasDraft {
                        Button { chat.stop() } label: {
                            ActionIcon(name: "stop", fallback: "stop.circle.fill", size: 40)
                        }
                        .foregroundStyle(.secondary)
                        .help("Stop")
                    } else {
                        Button { send() } label: {
                            ActionIcon(name: "send", fallback: "arrow.up.circle.fill", size: 40)
                        }
                        .foregroundStyle(canSend ? chat.tint.color : Color.secondary.opacity(0.4))
                        .disabled(!canSend)
                        .help("Send (Return)")
                    }
                }
                .buttonStyle(.plain)
                .frame(height: 36)
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 4)
    }

    /// Chips for the files waiting to go with the next message.
    private var attachments: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(files, id: \.self) { url in
                    HStack(spacing: 4) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable().frame(width: 16, height: 16)
                        Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: 180)
                        Button { files.removeAll { $0 == url } } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Remove")
                    }
                    .font(.callout)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(chat.tint.surface))
                    .overlay(Capsule().strokeBorder(chat.tint.border))
                    .help(url.path)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func add(_ urls: [URL]) {
        for u in urls where !files.contains(u) { files.append(u) }
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.prompt = "Attach"
        panel.message = "Choose files or folders to share"
        panel.directoryURL = chat.cwd
        if let w = chat.window {
            panel.beginSheetModal(for: w) { r in if r == .OK { add(panel.urls) } }
        } else if panel.runModal() == .OK {
            add(panel.urls)
        }
    }

    private func send() {
        guard canSend else { return }
        if files.isEmpty, draft.trimmingCharacters(in: .whitespacesAndNewlines) == "/mcp" {
            draft = ""
            AppState.shared.openConnections?()
            return
        }
        let text = (Classic.shared.on ? fmt.html() : nil) ?? draft, sending = files
        draft = ""
        files = []
        chat.send(text, files: sending)
    }
}

/// One transcript line.
///
/// Messages render as "screenname: message" in two colors: the user in
/// one, the buddy in Classic blue or the chat's tint. Message text is
/// pre-rendered by `ChatLine`, so this view only lays it out. System lines
/// are plain secondary text; errors carry a warning icon. Equatable on line
/// id, answered state, and chat identity so SwiftUI skips unchanged lines.
private struct LineView: View, Equatable {
    let line: ChatLine
    let answered: Bool
    let chat: Chat

    nonisolated static func == (a: LineView, b: LineView) -> Bool {
        a.line.id == b.line.id && a.answered == b.answered && a.chat === b.chat
    }

    var body: some View {
        switch line.kind {
        case .me:
            if let r = line.rendered {
                message(ChatLine.head(ChatLine.myName, color: Theme.me) + r)
            }
        case .agent:
            VStack(alignment: .leading, spacing: 8) {
                if let r = line.rendered {
                    message(ChatLine.head(chat.screenName, color: Classic.shared.on ? Classic.buddyBlue : chat.tint.color) + r)
                }
                if let c = line.choices { ChoiceCard(choices: c, answered: answered, chat: chat) }
            }
        case .system:
            Text(line.text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .textSelection(.enabled)
        case .error:
            Label(line.text, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
    }

    private func message(_ s: AttributedString) -> some View {
        let classic = Classic.shared.on
        let base = classic ? NSFont(name: "Times New Roman", size: 15) ?? .systemFont(ofSize: 15)
                           : NSFont.preferredFont(forTextStyle: .body)
        return MessageText(text: RichText.ns(s, base: base),
                           linkColor: NSColor(classic ? Classic.buddyBlue : chat.tint.color))
    }
}

/// A question from the agent, with each option as a button.
///
/// A single-choice card sends the clicked option. A multiple-choice card
/// ticks options instead and sends them together with Send. Options are
/// disabled once answered or while a reply is in progress. Reads `chat.busy`
/// itself so the enclosing `LineView` doesn't have to.
struct ChoiceCard: View {
    let choices: Choices
    let answered: Bool
    let chat: Chat
    @State private var picks: Set<String>

    /// `picks` pre-ticks options; tests use it to draw a ticked card.
    init(choices: Choices, answered: Bool, chat: Chat, picks: Set<String> = []) {
        self.choices = choices
        self.answered = answered
        self.chat = chat
        _picks = State(initialValue: picks)
    }

    var body: some View {
        let enabled = !answered && !chat.busy
        let accent = Classic.shared.on ? Classic.selection : chat.tint.color
        VStack(alignment: .leading, spacing: 6) {
            if !choices.question.isEmpty {
                Text(choices.question).font(.body.weight(.semibold))
            }
            ForEach(choices.options, id: \.self) { option in
                if choices.multiple {
                    let on = picks.contains(option)
                    ChoiceOption(title: option, checked: on, enabled: enabled, accent: accent) {
                        if on { picks.remove(option) } else { picks.insert(option) }
                    }
                } else {
                    ChoiceOption(title: option, checked: nil, enabled: enabled, accent: accent) {
                        chat.send(Choices.answer(option))
                    }
                }
            }
            if choices.multiple {
                HStack {
                    if !answered {
                        Text("Pick any, or type your own answer.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Send") { chat.send(choices.answer(picks: picks)) }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                        .disabled(!enabled || picks.isEmpty)
                }
            } else if !answered {
                Text("Or type your own answer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: 420, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.band.opacity(0.6)))
    }
}

/// One answer in a `ChoiceCard`: a full-width row that highlights and shows
/// the pointing hand under the mouse. `checked` is nil for single choice,
/// otherwise the row leads with a checkbox. `accent` is the chat's tint.
struct ChoiceOption: View {
    let title: String
    let checked: Bool?
    let enabled: Bool
    let accent: Color
    let action: () -> Void
    @State private var hovering: Bool

    /// `hovering` starts the row highlighted; tests use it to draw the hover look.
    init(title: String, checked: Bool?, enabled: Bool, accent: Color,
         hovering: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.checked = checked
        self.enabled = enabled
        self.accent = accent
        self.action = action
        _hovering = State(initialValue: hovering)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let checked {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(checked ? accent : .secondary)
                }
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(OptionStyle(hovering: hovering && enabled, checked: checked == true, accent: accent))
        .disabled(!enabled)
        .onContinuousHover { phase in
            switch phase {
            case .active:
                hovering = true
                if enabled { NSCursor.pointingHand.set() }
            case .ended:
                hovering = false
                NSCursor.arrow.set()
            }
        }
    }
}

/// The rounded fill behind a `ChoiceOption`: darker on hover and press, and
/// tinted when ticked.
private struct OptionStyle: ButtonStyle {
    let hovering: Bool
    let checked: Bool
    let accent: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = checked ? accent.opacity(configuration.isPressed ? 0.32 : hovering ? 0.26 : 0.18)
            : Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.11 : 0.06)
        configuration.label
            .foregroundStyle(Theme.ink.opacity(isEnabled ? 1 : 0.45))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}
