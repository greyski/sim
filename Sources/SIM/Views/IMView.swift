import SwiftUI

/// One IM window: a conversation with the agent.
/// Split into transcript and composer so typing and new lines each redraw only their half.
struct IMView: View {
    @State private var chat: Chat

    init(ref: IMRef) { _chat = State(initialValue: Chat(ref: ref)) }
    init(chat: Chat) { _chat = State(initialValue: chat) }

    var body: some View {
        let classic = Classic.shared.on
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                let icon = BuddyIcons.icon(for: chat.sessionId)
                IconColumn(icon: icon, motif: BuddyIcons.wall(for: chat.sessionId), hue: chat.tint.hue,
                           help: "Click to change \(chat.screenName)'s icon, color and background.",
                           sessionId: chat.sessionId, chat: chat)
                    .padding([.leading, .top], classic ? 0 : 6)
                TranscriptView(chat: chat)
                    .background(classic ? Classic.white : .clear)
                    .overlay { if classic { Rectangle().strokeBorder(Classic.boxBorder, lineWidth: 1) } }
            }
            if chat.openElsewhere { ElsewhereNote(chat: chat) }
            HStack(alignment: .top, spacing: 6) {
                let me = BuddyIconBook.shared
                IconColumn(icon: me.mine, motif: me.wallMotif, hue: WallColors.hue(me.wallColor),
                           help: "Your buddy icon. Change it in My Profile.",
                           tap: { AppState.shared.openProfile?() })
                ComposerView(chat: chat)
            }
            .fixedSize(horizontal: false, vertical: true)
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
            if !Task.isCancelled { chat.connect() }
        }
        .onDisappear { chat.close() }
    }
}

/// Shown while the chat is open elsewhere (usually a terminal), with Move Here to carry it on in SIM.
struct ElsewhereNote: View {
    let chat: Chat
    @State private var confirming = false
    @State private var moving = false
    @State private var problem: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "terminal")
            VStack(alignment: .leading, spacing: 2) {
                Text("\(chat.screenName) is open somewhere else, like a terminal.").font(.callout.weight(.semibold))
                Text(problem ?? "Move it here to keep chatting in SIM.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if moving { ProgressView().controlSize(.small) }
            Button("Move Here") { confirming = true }
                .disabled(moving)
        }
        .foregroundStyle(Theme.ink)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.band.opacity(0.7)))
        .padding(.horizontal, Classic.shared.on ? 0 : 6)
        .confirmationDialog("Move \(chat.screenName) into SIM?", isPresented: $confirming) {
            Button("Move Here") {
                moving = true
                Task {
                    problem = await chat.moveHere()
                    moving = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The chat closes where it's open now and carries on here. If it's busy there, try again when it's done.")
        }
    }
}

/// Sets the IM window title, "you : buddy - Instant Message".
/// Written to the `NSWindow` directly; `navigationTitle` doesn't reach plain windows.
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

/// The scrolling transcript. It doesn't read `busy`, so a reply starting or ending
/// doesn't rebuild every line.
///
/// Deliberately not lazy and no `defaultScrollAnchor(.bottom)`: both misplace the scroll
/// position on resize, so the view scrolls to the end explicitly instead.
private struct TranscriptView: View {
    let chat: Chat
    /// How many of the newest lines are on screen.
    @State private var shown = TranscriptView.page

    static let page = 80

    var body: some View {
        // Steps show in the status bubble under the buddy icon, not here.
        let all = chat.lines.filter { chat.naming ? $0.kind == .me : $0.kind != .step }
        let start = max(0, all.count - shown)
        ScrollViewReader { proxy in
            FadingScrollView(fade: Classic.shared.on ? nil : chat.tint.body,
                             onGrowAtBottom: { TranscriptView.scrollToEnd(proxy) }) {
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
                    // Bottom margin so scrolling to it shows the last row in full (8 + 8 spacing).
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

/// The "<buddy> is <verb>..." line shown while a reply is in progress or its messages
/// are still arriving. As the main reader of `typing`, it's the only row that redraws
/// when a reply starts or ends.
private struct TypingRow: View {
    let chat: Chat
    let scroll: () -> Void

    var body: some View {
        if chat.typing {
            ActivityText(chat.naming ? "Your buddy is signing on" : "\(chat.screenName) is \(chat.verb.lowercased())")
            .onAppear(perform: scroll)
            .onDisappear(perform: scroll)
        }
    }
}

/// "ChatWizard_Ghost has 2 background tasks running" while helpers or background
/// commands work; hovering lists what each is doing.
private struct HelpersRow: View {
    let chat: Chat
    let scroll: () -> Void

    var body: some View {
        let n = chat.helpers.count
        if n > 0 {
            ActivityText("\(chat.screenName) has \(n) background task\(n == 1 ? "" : "s") running")
                .help(chat.helpers.joined(separator: "\n"))
                .onAppear(perform: scroll)
                .onDisappear(perform: scroll)
        }
        if chat.sideAnswers > 0 {
            ActivityText("\(chat.screenName) is answering you on the side")
                .help("Your message didn't stop the work. A copy of this chat is answering it.")
                .onAppear(perform: scroll)
                .onDisappear(perform: scroll)
        }
    }
}

/// A bold status line ending in cycling dots; unfilled dots are drawn clear so the width holds.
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

/// The bottom of an IM window: attachments, formatting bar, message box, and buttons.
/// While a reply runs, Send becomes Stop unless there's a draft; a draft sent mid-reply
/// is triaged (see `Triage`).
private struct ComposerView: View {
    let chat: Chat
    @State private var draft = ""
    @State private var textHeight: CGFloat = 68
    @State private var files: [URL] = []
    @State private var fmt = FormatController()

    /// The session is active in another process, so the window is read-only.
    /// Reads only this chat's presence, not the app-wide set.
    private var live: Bool {
        guard let sid = chat.sessionId else { return false }
        return AppState.shared.presence(sid).elsewhere
    }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty
    }

    private var canSend: Bool {
        !live && !chat.openElsewhere &&
            (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty)
    }

    var body: some View {
        let _ = fmt.chatKey = { [chat] in chat.sessionId }
        let me = BuddyIconBook.shared.tint
        VStack(alignment: .leading, spacing: 6) {
            if !files.isEmpty { attachments }
            if Classic.shared.on { FormatBar(fmt: fmt, enabled: !live).padding(.horizontal, 2) }
            HStack(alignment: .bottom, spacing: 8) {
                ComposerText(text: $draft, height: $textHeight,
                             placeholder: live ? "Running in another window. Quit it there to chat here." : "Message \(chat.screenName)",
                             enabled: !live,
                             cursor: me.platformAccent,
                             rich: Classic.shared.on,
                             format: fmt,
                             onSubmit: send,
                             onFiles: add)
                    .frame(height: textHeight)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: Classic.shared.on ? 2 : 12)
                        .fill(Classic.shared.on ? Classic.white : me.surface))
                    .overlay(RoundedRectangle(cornerRadius: Classic.shared.on ? 2 : 12)
                        .strokeBorder(Classic.shared.on ? Classic.boxBorder : me.border))

                VStack(spacing: 6) {
                    Button(action: pick) {
                        ActionIcon(name: "attach", fallback: "paperclip", size: 36)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(live ? Color.secondary.opacity(0.4) : me.color)
                    .disabled(live)
                    .help("Attach Files…")

                    Group {
                        if chat.typing && !hasDraft {
                            Button { chat.stop() } label: {
                                ActionIcon(name: "stop", fallback: "stop.circle.fill", size: 36)
                            }
                            .foregroundStyle(.secondary)
                            .help("Stop")
                        } else {
                            Button { send() } label: {
                                ActionIcon(name: "send", fallback: "arrow.up.circle.fill", size: 36)
                            }
                            .foregroundStyle(canSend ? me.color : Color.secondary.opacity(0.4))
                            .disabled(!canSend)
                            .help("Send (Return)")
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(height: 36)
                }
                // The art fills its square; lift it so the feet sit inside the box.
                .padding(.bottom, 6)
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 4)
    }

    /// Chips for files waiting to go with the next message.
    private var attachments: some View {
        let me = BuddyIconBook.shared.tint
        return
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
                    .background(Capsule().fill(me.surface))
                    .overlay(Capsule().strokeBorder(me.border))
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

/// One transcript line, "screenname: message".
/// Equatable on id, answered state and chat so SwiftUI skips unchanged lines.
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
        case .system, .step:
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

/// A question from the agent: one button per option, or checkboxes plus Send.
/// Reads `chat.busy` itself so the enclosing `LineView` doesn't have to.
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

/// One answer row in a `ChoiceCard`. `checked` is nil for single choice.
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

/// The fill behind a `ChoiceOption`: darker on hover and press, tinted when ticked.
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
