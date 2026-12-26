import SwiftUI

/// One IM window: a conversation with the agent.
/// Split into transcript and composer so typing and new lines each redraw only their half.
struct IMView: View {
    @State private var chat: Chat
    /// Files waiting to go with the next message; dropping anywhere on the window adds them.
    @State private var files: [URL] = []
    @State private var dropping = false

    init(ref: IMRef) { _chat = State(initialValue: Chat(ref: ref)) }
    init(chat: Chat) { _chat = State(initialValue: chat) }

    var body: some View {
        let classic = Classic.shared.on
        Group {
            if classic { classicLayout } else { modernLayout }
        }
        .overlay { if dropping { DropHighlight(tint: classic ? Classic.selection : chat.tint.color) } }
        .dropDestination(for: URL.self) { urls, _ in
            let found = urls.filter(\.isFileURL)
            guard !found.isEmpty, !chat.openElsewhere else { return false }
            for u in found where !files.contains(u) { files.append(u) }
            return true
        } isTargeted: { dropping = $0 }
        .focusedSceneValue(\.chat, chat)
        .background(ShortcutWatcher(key: "f", action: chat.find))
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

    /// Classic Mode: icon columns beside the transcript and the composer, AIM style.
    private var classicLayout: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                IconColumn(icon: BuddyIcons.icon(for: chat.sessionId), motif: BuddyIcons.wall(for: chat.sessionId),
                           hue: chat.tint.hue,
                           help: "Click to change \(chat.screenName)'s model, icon, color and background.",
                           chat: chat, turn: chat)
                TranscriptView(chat: chat)
                    .classicBox()
            }
            notes
            HStack(alignment: .top, spacing: 6) {
                let me = BuddyIconBook.shared
                IconColumn(icon: me.mine, motif: me.wallMotif, hue: me.tint.hue,
                           help: "Your buddy icon. Change it in My Profile.",
                           tap: { AppState.shared.openProfile?() }, mine: true)
                ComposerView(chat: chat, files: $files)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(6)
    }

    /// The buddy across the top, then the transcript, then just the composer.
    private var modernLayout: some View {
        VStack(spacing: 6) {
            BuddyHeader(chat: chat)
            TranscriptView(chat: chat)
            notes
            ComposerView(chat: chat, files: $files)
                .fixedSize(horizontal: false, vertical: true)
                .padding([.horizontal, .bottom], 6)
        }
    }

    @ViewBuilder private var notes: some View {
        if chat.openElsewhere { ElsewhereNote(chat: chat) }
        else if !chat.agent.signedIn { SignedOutNote(agent: chat.agent.name) }
    }
}

/// The outline shown while files are dragged over an IM window.
private struct DropHighlight: View {
    let tint: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(tint, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
            .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.08)))
            .overlay {
                Label("Drop to attach", systemImage: "paperclip")
                    .font(.headline)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(.regularMaterial))
            }
            .padding(4)
            .allowsHitTesting(false)
    }
}

extension FocusedValues {
    /// The chat in the key IM window, for menu commands.
    @Entry var chat: Chat?
}

/// Shown while the chat's agent is signed out: the chat stays readable, and connecting it carries it on.
struct SignedOutNote: View {
    let agent: String
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "person.crop.circle.badge.xmark")
            VStack(alignment: .leading, spacing: 2) {
                Text("\(agent) is signed out.").font(.callout.weight(.semibold))
                Text("Connect it in Agents to keep chatting. Everything here stays saved.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Connect") { openWindow(id: "agents") }
        }
        .foregroundStyle(Theme.ink)
        .noteBackground()
        .padding(.horizontal, Classic.shared.on ? 0 : 6)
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
        .noteBackground()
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
    /// Whether the reader is at the newest lines; new activity only scrolls then,
    /// so someone rereading history isn't pulled back down.
    @State private var following = true
    /// The first line shown, frozen while scrolled up so new lines never shift the page.
    @State private var pinnedStart: Int?
    /// Lines that arrived while scrolled up, for the "new messages" pill.
    @State private var unread = 0
    /// Which match is selected, counting from the oldest.
    @State private var current = 0

    static let page = 80

    var body: some View {
        // Steps show in the status bubble under the buddy icon, not here.
        let all = chat.lines.filter { chat.naming ? $0.kind == .me : $0.kind != .step }
        let start = pinnedStart.map { min($0, all.count) } ?? max(0, all.count - shown)
        let query = chat.findText
        let matches = chat.finding && !query.isEmpty
            ? all.filter { TextSearch.contains(query, in: $0.searchable) }.map(\.id) : []
        let selected = matches.indices.contains(current) ? matches[current] : nil
        let hits = Set(matches)
        ScrollViewReader { proxy in
          VStack(spacing: 0) {
            if chat.finding {
                // Its own strip above the transcript, so it never covers the first line.
                HStack {
                    Spacer(minLength: 0)
                    FindBar(chat: chat, position: matches.isEmpty ? nil : current, count: matches.count) { step in
                        guard !matches.isEmpty else { return }
                        current = (current + step + matches.count) % matches.count
                        reveal(matches[current], in: all, start: start, proxy: proxy)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                Divider()
            }
            FadingScrollView(fade: Classic.shared.on ? nil : chat.tint.body,
                             onGrowAtBottom: { TranscriptView.scrollToEnd(proxy) },
                             atBottom: $following) {
                VStack(alignment: .leading, spacing: 8) {
                    if start > 0 {
                        Button("Show earlier messages (\(start))") {
                            let anchor = all[start].id
                            shown += 200
                            pinnedStart = pinnedStart.map { max(0, $0 - 200) }
                            Task { proxy.scrollTo(anchor, anchor: .top) }
                        }
                        .buttonStyle(.link)
                        .font(.callout)
                        .frame(maxWidth: .infinity)
                    }
                    ForEach(all[start...]) { line in
                        LineView(line: line,
                                 answered: chat.answered.contains(line.id),
                                 chat: chat,
                                 highlight: hits.contains(line.id) ? query : nil,
                                 selected: line.id == selected)
                            .id(line.id)
                    }
                    TypingRow(chat: chat) { follow(proxy) }
                    HelpersRow(chat: chat) { follow(proxy) }
                    // Bottom margin so scrolling to it shows the last row in full (8 + 8 spacing).
                    Color.clear.frame(height: 8).id(TranscriptView.end)
                }
                .padding([.horizontal, .top], 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.openURL, OpenURLAction { LinkOpener.open($0) })
            }
            .overlay { LoadingSpinner(chat: chat) }
            .onChange(of: chat.findText) { showNewest(matches, in: all, start: start, proxy: proxy) }
            .overlay(alignment: .bottom) {
                if unread > 0 {
                    NewMessagesPill(count: unread, tint: chat.tint.color) { TranscriptView.scrollToEnd(proxy) }
                        .padding(.bottom, 10)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: unread > 0)
            .onAppear {
                if matches.isEmpty { TranscriptView.scrollToEnd(proxy) }
                else { showNewest(matches, in: all, start: start, proxy: proxy) }
            }
            .onChange(of: all.count) { old, new in
                if !following, new > old { unread += new - old }
                follow(proxy)
            }
            .onChange(of: following) { _, now in
                if now {
                    if let p = pinnedStart { shown = max(shown, all.count - p) }
                    pinnedStart = nil
                    unread = 0
                } else {
                    pinnedStart = start
                }
            }
            .onChange(of: chat.sent) { TranscriptView.scrollToEnd(proxy) }
          }
        }
    }

    /// Selects the newest match and scrolls to it.
    private func showNewest(_ matches: [UUID], in all: [ChatLine], start: Int, proxy: ScrollViewProxy) {
        current = max(0, matches.count - 1)
        if let id = matches.last { reveal(id, in: all, start: start, proxy: proxy) }
    }

    /// Scrolls a line to the middle, first showing it if it's among the earlier messages.
    private func reveal(_ id: UUID, in all: [ChatLine], start: Int, proxy: ScrollViewProxy) {
        if let i = all.firstIndex(where: { $0.id == id }), i < start {
            if pinnedStart != nil { pinnedStart = i } else { shown = all.count - i }
        }
        Task { @MainActor in proxy.scrollTo(id, anchor: .center) }
    }

    /// Keeps the newest lines in view, unless the reader has scrolled up.
    private func follow(_ proxy: ScrollViewProxy) {
        if following { TranscriptView.scrollToEnd(proxy) }
    }

    static let end = "end"

    /// Scrolls after the current update, once new rows have been laid out.
    static func scrollToEnd(_ proxy: ScrollViewProxy) {
        Task { @MainActor in proxy.scrollTo(TranscriptView.end, anchor: .bottom) }
    }
}

/// Find in Chat: a search field with the match count and arrows. Return and Cmd-G go to
/// the next match, Shift with either goes back, and Escape closes it.
private struct FindBar: View {
    @Bindable var chat: Chat
    let position: Int?
    let count: Int
    let move: (Int) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find in chat", text: $chat.findText)
                .textFieldStyle(.plain)
                .frame(width: 160)
                .focused($focused)
                .onSubmit { move(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? -1 : 1) }
                .onExitCommand(perform: close)
            if !chat.findText.isEmpty {
                Text(position.map { "\($0 + 1) of \(count)" } ?? "Not found")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Button { move(-1) } label: { Image(systemName: "chevron.up") }
                .help("Previous Match (Shift-Command-G)")
            Button { move(1) } label: { Image(systemName: "chevron.down") }
                .help("Next Match (Command-G)")
            Button(action: close) { Image(systemName: "xmark.circle.fill") }
                .help("Close")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color(nsColor: .textBackgroundColor)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
        .background(ShortcutWatcher(key: "g") { move(1) })
        .background(ShortcutWatcher(key: "g", shift: true) { move(-1) })
        .onAppear { focused = true }
        .onChange(of: chat.findAsked) { focused = true }
    }

    private func close() {
        chat.findText = ""
        chat.finding = false
    }
}

/// A spinner over the transcript while history loads. Reads `loading` itself, so the
/// transcript doesn't redraw when loading finishes.
private struct LoadingSpinner: View {
    let chat: Chat

    var body: some View {
        if chat.loading { ProgressView().controlSize(.regular) }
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
            ActivityText(chat.naming ? "Your buddy is signing on" : "\(chat.screenName) is \(chat.verb.lowercased())",
                         scroll: scroll)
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
            ActivityText("\(chat.screenName) has \(n) background task\(n == 1 ? "" : "s") running", scroll: scroll)
                .help(chat.helpers.joined(separator: "\n"))
        }
        if chat.sideAnswers > 0 {
            ActivityText("\(chat.screenName) is answering you on the side", scroll: scroll)
                .help("Your message didn't stop the work. A copy of this chat is answering it.")
        }
    }
}

/// The bottom of an IM window: attachments, formatting bar, message box, and buttons.
/// While a reply runs, Send becomes Stop unless there's a draft; a draft sent mid-reply
/// is triaged (see `Triage`).
private struct ComposerView: View {
    let chat: Chat
    @Binding var files: [URL]
    @State private var draft = ""
    @State private var textHeight: CGFloat = 68
    /// Earlier messages for the Up and Down arrows, gathered on first use.
    @State private var recall: InputHistory?
    @State private var fmt = FormatController()
    @State private var pasted = PastedText()

    /// The session is active in another process, so the window is read-only.
    /// Reads only this chat's presence, not the app-wide set.
    private var live: Bool {
        guard let sid = chat.sessionId else { return false }
        return AppState.shared.presence(sid).elsewhere
    }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty
    }

    private var canSend: Bool { !live && !chat.openElsewhere && chat.agent.signedIn && hasDraft }

    var body: some View {
        let me = chat.tint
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
                             onFiles: add,
                             onLongPaste: { pasted.placeholder(for: $0) },
                             onEscape: escape,
                             onArrow: arrow)
                    .frame(height: textHeight)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: Classic.shared.on ? 2 : 12)
                        .fill(Classic.shared.on ? Classic.white : me.surface))
                    .overlay(RoundedRectangle(cornerRadius: Classic.shared.on ? 2 : 12)
                        .strokeBorder(Classic.shared.on ? Classic.boxBorder : me.border))

                VStack(spacing: 6) {
                    Button(action: pick) {
                        ActionIcon(name: "paperclip", fallback: "paperclip", size: 36)
                    }
                    .buttonStyle(.plain)
                    .handCursor()
                    .foregroundStyle(live ? Color.secondary.opacity(0.4) : me.color)
                    .disabled(live)
                    .help("Attach Files…")

                    Group {
                        if chat.typing && !hasDraft {
                            Button { chat.stop() } label: {
                                ActionIcon(name: "stop_button", fallback: "stop.circle.fill", size: 36, masked: true)
                            }
                            .handCursor()
                            .foregroundStyle(.secondary)
                            .help("Stop")
                        } else {
                            Button { send() } label: {
                                ActionIcon(name: "play_button", fallback: "arrow.up.circle.fill", size: 36, masked: true)
                            }
                            .handCursor()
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
        .onChange(of: chat.sessionId, initial: true) { fmt.chatKey = { [chat] in chat.sessionId } }
    }

    /// Chips for files waiting to go with the next message.
    private var attachments: some View {
        let me = chat.tint
        return FlowLayout(spacing: 6) {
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

    /// Escape stops the reply in progress.
    private func escape() -> Bool {
        guard chat.typing else { return false }
        chat.stop()
        return true
    }

    /// Up recalls earlier messages into an empty box; Down steps back toward the newest.
    private func arrow(_ up: Bool) -> String? {
        var history = recall ?? InputHistory(chat.lines.filter { $0.kind == .me }.map {
            MessageHTML.plain($0.text).components(separatedBy: "\n\nAttached:\n")[0]
        })
        let text = up ? history.older(draft: draft) : history.newer(draft: draft)
        recall = history
        return text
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
        // Downloads the first time; after that the panel reopens wherever it was last used.
        if UserDefaults.standard.object(forKey: "NSNavLastRootDirectory") == nil {
            panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        }
        let start = Date()
        let done = { (r: NSApplication.ModalResponse) in
            Log.info("attach: panel closed after \(String(format: "%.1f", Date().timeIntervalSince(start)))s, \(r == .OK ? panel.urls.count : 0) picked")
            if r == .OK { add(panel.urls) }
        }
        // A window already showing a sheet would queue this one behind it, unseen.
        if let w = chat.window, w.isVisible, w.attachedSheet == nil {
            Log.info("attach: opening panel as a sheet")
            panel.beginSheetModal(for: w, completionHandler: done)
        } else {
            Log.info("attach: opening panel on its own (window \(chat.window == nil ? "missing" : "busy"))")
            done(panel.runModal())
        }
    }

    private func send() {
        guard canSend else { return }
        if files.isEmpty, chat.agent.toolServers != nil, draft.trimmingCharacters(in: .whitespacesAndNewlines) == "/mcp" {
            draft = ""
            AppState.shared.openConnections?()
            return
        }
        let html = Classic.shared.on ? fmt.html() : nil
        let typed = html ?? draft, sending = files
        let text = pasted.expand(typed, escape: html == nil ? { $0 } : MessageHTML.escapeText)
        draft = ""
        files = []
        pasted = PastedText()
        recall = nil
        // The transcript keeps the short stand-ins; the agent gets the full text.
        chat.send(text, files: sending, shown: text == typed ? nil : typed)
    }
}

/// One transcript line, "screenname: message".
/// Equatable on id, answered state and chat so SwiftUI skips unchanged lines.
private struct LineView: View, Equatable {
    let line: ChatLine
    let answered: Bool
    let chat: Chat
    /// Find's search text, marked wherever it appears in this line.
    var highlight: String? = nil
    /// This line holds the selected match.
    var selected = false

    nonisolated static func == (a: LineView, b: LineView) -> Bool {
        a.line.id == b.line.id && a.answered == b.answered && a.chat === b.chat
            && a.highlight == b.highlight && a.selected == b.selected
    }

    var body: some View {
        content
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 6).fill(Color.yellow.opacity(0.18)).padding(-4)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch line.kind {
        case .me:
            if let r = line.rendered {
                message(ChatLine.lead(ChatLine.head(ChatLine.myName, color: Theme.me), r))
            }
        case .agent:
            VStack(alignment: .leading, spacing: 8) {
                if let r = line.rendered {
                    let head = ChatLine.head(chat.screenName, color: Classic.shared.on ? Classic.buddyBlue : chat.tint.color)
                    message(ChatLine.lead(head, r))
                }
                if let c = line.choices { ChoiceCard(choices: c, answered: answered, chat: chat) }
                if let offer = line.split {
                    ChoiceCard(choices: offer.question, answered: answered, chat: chat) {
                        TopicSplit.answer($0, offer: offer, line: line, in: chat)
                    }
                }
            }
        case .system, .note, .step:
            Text(marked(line.text))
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
        let text = NSMutableAttributedString(attributedString: RichText.ns(s, base: base))
        for r in TextSearch.ranges(of: highlight ?? "", in: text.string) {
            text.addAttribute(.backgroundColor, value: NSColor.findHighlightColor.withAlphaComponent(0.6),
                              range: NSRange(r, in: text.string))
        }
        return MessageText(text: text, linkColor: NSColor(classic ? Classic.buddyBlue : chat.tint.color))
    }

    private func marked(_ s: String) -> AttributedString {
        var out = AttributedString(s)
        for r in TextSearch.ranges(of: highlight ?? "", in: s) {
            if let a = Range(r, in: out) { out[a].backgroundColor = Color(nsColor: .findHighlightColor).opacity(0.6) }
        }
        return out
    }
}

/// A question from the agent: one button per option, or checkboxes plus Send.
/// Stays clickable while the agent works; the answer is sent like any message typed mid-reply.
struct ChoiceCard: View {
    let choices: Choices
    let answered: Bool
    let chat: Chat
    /// Handles a single-choice pick; by default it's sent as the answer.
    let pick: ((String) -> Void)?
    @State private var picks: Set<String>

    /// `picks` pre-ticks options; tests use it to draw a ticked card.
    init(choices: Choices, answered: Bool, chat: Chat, picks: Set<String> = [],
         pick: ((String) -> Void)? = nil) {
        self.choices = choices
        self.answered = answered
        self.chat = chat
        self.pick = pick
        _picks = State(initialValue: picks)
    }

    var body: some View {
        let enabled = !answered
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
                        if let pick { pick(option) } else { chat.send(Choices.answer(option)) }
                    }
                }
            }
            if choices.multiple && !answered {
                HStack {
                    Text("Pick any, or type your own answer.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Send") { chat.send(choices.answer(picks: picks)) }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                        .disabled(picks.isEmpty)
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
                    Checkbox(on: checked, tint: accent)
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
