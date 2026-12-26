import SwiftUI
import SIMCore

/// One buddy's chat: a header band with the buddy's icon over its wallpaper,
/// the transcript, and the composer over your own wallpaper.
struct ChatScreen: View {
    let chat: String
    private var link = PhoneLink.shared
    @State private var composing = false
    /// Find in Chat is open.
    @State private var finding = false
    @State private var findText = ""

    init(chat: String) { self.chat = chat }

    var body: some View {
        let buddy = link.buddy(chat)
        let tint = buddy?.look ?? Tint.all[0]
        VStack(spacing: 0) {
            ChatHeader(chat: chat) { finding = true }
            if let usage = link.usage(for: buddy?.agent) {
                UsageBars(limits: usage, tint: tint.color, active: link.buddies.contains(where: \.busy))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            }
            TranscriptView(chat: chat, composing: composing, finding: $finding, findText: $findText)
            if buddy?.elsewhere == true { ElsewhereNote(chat: chat) }
            else if buddy?.signedOut == true { SignedOutNote(chat: chat) }
            Composer(chat: chat, composing: $composing)
        }
        .background(tint.body.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(buddy?.screenName ?? "").font(.headline).foregroundStyle(tint.color)
                    if let t = buddy?.title { Text(t).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
        }
        .onAppear {
            link.open(chat)
            #if DEBUG
            sampleState()
            #endif
        }
        .onDisappear { link.close(chat) }
    }

    #if DEBUG
    /// In demo mode, for screenshots: `-elsewhere YES` marks the buddy open in a terminal a moment in,
    /// `-helpers YES` starts background tasks and a side answer, and `-find <text>` opens Find.
    private func sampleState() {
        let d = UserDefaults.standard
        guard link.demo else { return }
        if d.bool(forKey: "elsewhere") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                link.apply(.buddies(link.buddies.map { b in
                    var b = b
                    if b.id == chat { b.elsewhere = true }
                    return b
                }))
            }
        }
        if d.bool(forKey: "helpers") {
            link.apply(.status(chat: chat, Wire.Status(busy: false, verb: "",
                                                       helpers: ["Running the test suite", "Searching the docs for retry limits"],
                                                       sideAnswers: 1)))
        }
        if let q = d.string(forKey: "find") {
            Task { @MainActor in
                finding = true
                findText = q
            }
        }
    }
    #endif
}

/// Shown while the chat's agent is signed off on the Mac: the chat stays readable.
private struct SignedOutNote: View {
    let chat: String
    private var link = PhoneLink.shared

    init(chat: String) { self.chat = chat }

    var body: some View {
        let buddy = link.buddy(chat)
        let tint = buddy?.look ?? Tint.all[0]
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "person.crop.circle.badge.xmark").foregroundStyle(tint.color)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(link.agentName(buddy?.agent)) is signed off on your Mac.").font(.footnote.weight(.semibold))
                Text("Sign on there to keep chatting. Everything here stays saved.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.surface)
        .overlay(alignment: .top) { Rectangle().fill(tint.border).frame(height: 0.5) }
    }
}

/// Shown while the chat is open elsewhere (usually a terminal), with Move Here to carry it on
/// in SIM. Messages from here can't reach it until then.
private struct ElsewhereNote: View {
    let chat: String
    private var link = PhoneLink.shared
    @State private var confirming = false
    @State private var moving = false

    init(chat: String) { self.chat = chat }

    var body: some View {
        let buddy = link.buddy(chat)
        let tint = buddy?.look ?? Tint.all[0]
        let name = buddy?.screenName ?? ""
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "terminal").foregroundStyle(tint.color)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(name) is open somewhere else, like a terminal.").font(.footnote.weight(.semibold))
                Text("Move it here to keep chatting from your iPhone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if moving { ProgressView().controlSize(.small) }
            Button("Move Here") { confirming = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(tint.color)
                .disabled(moving)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.surface)
        .overlay(alignment: .top) { Rectangle().fill(tint.border).frame(height: 0.5) }
        .confirmationDialog("Move \(name) here?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Move Here") {
                moving = true
                link.moveHere(chat)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The chat closes where it's open now and carries on in SIM. If it's busy there, try again when it's done.")
        }
        // A finished notice from the Mac means it moved or couldn't.
        .onChange(of: link.notice) { _, n in if n?.done == true { moving = false } }
        .task(id: moving) {
            guard moving else { return }
            try? await Task.sleep(for: .seconds(30))
            moving = false
        }
    }
}

// MARK: Header

/// The buddy's icon over its tinted wallpaper, which drifts while the buddy works,
/// with what it's doing in a bubble beside it and its model in the corner.
private struct ChatHeader: View {
    let chat: String
    /// Opens Find in Chat.
    let find: () -> Void
    private var link = PhoneLink.shared

    init(chat: String, find: @escaping () -> Void) {
        self.chat = chat
        self.find = find
    }

    var body: some View {
        let buddy = link.buddy(chat)
        let tint = buddy?.look ?? Tint.all[0]
        let icon = buddy?.icon ?? IconCatalog.robot
        HStack(alignment: .center, spacing: 0) {
            BuddyIcon(icon: icon, tint: tint, size: 60, tile: false)
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            DoingBubble(chat: chat)
                .frame(maxWidth: .infinity, alignment: .leading)
            // Beside the bubble rather than over it, so the bubble always ends first.
            VStack(alignment: .trailing, spacing: 0) {
                Button(action: find) {
                    Image(systemName: "magnifyingglass")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                        .background(.regularMaterial, in: Circle())
                        .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Find in Chat")
                Spacer(minLength: 0)
                ModelTag(chat: chat)
                    .offset(y: 2)
            }
            .padding(.leading, 6)
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(height: 84)
        .frame(maxWidth: .infinity)
        .background {
            Wallpaper(motif: buddy?.wall ?? icon, hue: tint.hue, moving: link.status[chat]?.busy == true,
                      pace: link.status[chat]?.pace ?? Pace.normal)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(tint.border).frame(height: 0.5) }
    }
}

/// The agent's latest step as a speech bubble aimed at the icon. It pops in,
/// swaps as the work moves on, and pops away when the reply arrives.
private struct DoingBubble: View {
    let chat: String
    private var link = PhoneLink.shared

    init(chat: String) { self.chat = chat }

    private var doing: String? {
        guard link.status[chat]?.busy == true, let last = link.lines[chat]?.last, last.kind == .step else { return nil }
        return last.text
    }

    var body: some View {
        let text = doing
        ZStack(alignment: .leading) {
            if let text {
                HStack(spacing: -1) {
                    BubbleTail()
                        .fill(.background)
                        .frame(width: 12, height: 7)
                        .rotationEffect(.degrees(-90))
                        .frame(width: 7, height: 12)
                        .zIndex(1)
                    Text(text)
                        .id(text)
                        .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity), removal: .opacity))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                .padding(.leading, 6)
                .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: text)
        .allowsHitTesting(false)
    }
}

/// The buddy's agent mark over the model it runs; tap to pick another.
private struct ModelTag: View {
    let chat: String
    private var link = PhoneLink.shared
    @State private var picks = 0

    init(chat: String) { self.chat = chat }

    var body: some View {
        let buddy = link.buddy(chat)
        Menu {
            Picker("Model", selection: Binding(
                get: { buddy?.modelOverride ?? "" },
                set: { alias in
                    picks += 1
                    link.setModel(alias.isEmpty ? nil : alias, for: chat)
                })) {
                Text("Default").tag("")
                ForEach(link.models(for: buddy?.agent)) { Text($0.label).tag($0.alias) }
            }
        } label: {
            VStack(spacing: 2) {
                AgentMark(icon: link.agentIcon(buddy?.agent), color: .primary, size: 18)
                HStack(spacing: 3) {
                    Text(buddy?.model ?? "Default")
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
        }
        .tint(.primary)
        .sensoryFeedback(.selection, trigger: picks)
        .accessibilityLabel("Model: \(buddy?.model ?? "Default")")
        .accessibilityHint("Picks the model this buddy uses")
    }
}

// MARK: Transcript

/// The scrolling transcript. Steps show in the header bubble, not here.
private struct TranscriptView: View {
    let chat: String
    /// The keyboard is up, so the end should stay in view.
    let composing: Bool
    @Binding var finding: Bool
    @Binding var findText: String
    private var link = PhoneLink.shared
    @State private var shown = TranscriptView.page
    /// Which match is selected, counting from the oldest.
    @State private var current = 0

    /// Messages shown at first, and added per "Show earlier".
    static let page = 80
    static let end = "end"

    /// Whether the reader is at the newest lines; new activity only scrolls then,
    /// so someone rereading history isn't pulled back down.
    @State private var following = true
    @State private var follow = ScrollFollow()
    /// True while the reader's finger is moving the transcript, or it's still gliding.
    @State private var touching = false
    /// The transcript's frame within the scroll view.
    @State private var content: CGRect = .zero
    /// The first line shown, frozen while scrolled up so new lines never shift the page.
    @State private var pinnedStart: Int?
    /// Lines that arrived while scrolled up, for the "new messages" pill.
    @State private var unread = 0
    @State private var viewport: CGFloat = 0

    init(chat: String, composing: Bool, finding: Binding<Bool>, findText: Binding<String>) {
        self.chat = chat
        self.composing = composing
        _finding = finding
        _findText = findText
    }

    var body: some View {
        let buddy = link.buddy(chat)
        let tint = buddy?.look ?? Tint.all[0]
        let lines = link.lines[chat]
        let all = (lines ?? []).filter { $0.kind != .step }
        let start = pinnedStart.map { min($0, all.count) } ?? max(0, all.count - shown)
        let query = findText
        let matches = finding && !query.isEmpty
            ? all.filter { TextSearch.contains(query, in: MessageCache.searchable($0)) }.map(\.id) : []
        let selected = matches.indices.contains(current) ? matches[current] : nil
        let hits = Set(matches)
        ScrollViewReader { proxy in
          VStack(spacing: 0) {
            if finding {
                // Its own strip above the transcript, so it never covers the first line.
                FindBar(text: $findText, position: matches.isEmpty ? nil : current, count: matches.count,
                        tint: tint) { step in
                    guard !matches.isEmpty else { return }
                    current = (current + step + matches.count) % matches.count
                    reveal(matches[current], in: all, start: start, proxy: proxy)
                } close: {
                    findText = ""
                    finding = false
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if start > 0 {
                        Button("Show earlier messages (\(start))") {
                            let anchor = all[start].id
                            shown += TranscriptView.page
                            pinnedStart = pinnedStart.map { max(0, $0 - TranscriptView.page) }
                            Task { proxy.scrollTo(anchor, anchor: .top) }
                        }
                        .font(.footnote)
                        .frame(maxWidth: .infinity)
                    }
                    ForEach(all[start...]) { line in
                        LineView(line: line, chat: chat, me: link.profile.name, myTint: link.profile.tint,
                                 buddy: buddy?.screenName ?? "", tint: tint,
                                 highlight: hits.contains(line.id) ? query : nil, selected: line.id == selected)
                            .id(line.id)
                    }
                    TypingRow(chat: chat, name: buddy?.screenName ?? "") { follow(proxy) }
                    HelpersRow(chat: chat, name: buddy?.screenName ?? "") { follow(proxy) }
                    Color.clear.frame(height: 2).id(TranscriptView.end)
                }
                .padding(16)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(TranscriptView.space)) } action: { f in
                    let grew = f.height > content.height + 0.5
                    // Content sliding down under a finger is the reader going back to earlier messages.
                    if touching, !grew, f.minY > content.minY + 0.5 { follow.readerScrolledUp(canMove: true) }
                    content = f
                    if !grew { follow.moved(to: f.maxY - viewport) }
                    syncFollowing()
                }
            }
            .coordinateSpace(.named(TranscriptView.space))
            .modifier(TracksTouchScrolling(touching: $touching))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport = $0 }
            // Something taking room below, like a note, keeps the newest lines in view.
            .onChange(of: viewport) { old, new in if new < old { follow(proxy) } }
            .overlay {
                // History hasn't arrived from the Mac yet.
                if lines == nil { ProgressView().controlSize(.large) }
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(OpensAtBottom())
            .onAppear { scrollToEnd(proxy, animated: false) }
            // Your own message always brings you to the bottom.
            .onChange(of: all.last?.id) { if all.last?.kind == .me { scrollToEnd(proxy) } else { follow(proxy) } }
            .onChange(of: all.count) { old, new in
                if !following, new > old { unread += new - old }
                follow(proxy)
            }
            .overlay(alignment: .bottom) {
                if unread > 0 {
                    NewMessagesPill(count: unread, tint: tint.color) { scrollToEnd(proxy) }
                        .padding(.bottom, 10)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: unread > 0)
            .onChange(of: composing) { if composing { scrollToEnd(proxy) } }
            .onChange(of: following) { _, now in
                if now {
                    if let p = pinnedStart { shown = max(shown, all.count - p) }
                    pinnedStart = nil
                    unread = 0
                } else {
                    pinnedStart = start
                }
            }
            .onChange(of: findText) { showNewest(matches, in: all, start: start, proxy: proxy) }
          }
          .animation(.smooth(duration: 0.2), value: finding)
        }
    }

    nonisolated private static let space = "transcript"

    /// Selects the newest match and scrolls to it.
    private func showNewest(_ matches: [String], in all: [Wire.Line], start: Int, proxy: ScrollViewProxy) {
        current = max(0, matches.count - 1)
        if let id = matches.last { reveal(id, in: all, start: start, proxy: proxy) }
    }

    /// Scrolls a line to the middle, first showing it if it's among the earlier messages.
    private func reveal(_ id: String, in all: [Wire.Line], start: Int, proxy: ScrollViewProxy) {
        if let i = all.firstIndex(where: { $0.id == id }), i < start {
            if pinnedStart != nil { pinnedStart = i } else { shown = all.count - i }
        }
        Task { @MainActor in
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
        }
    }

    /// Keeps the newest lines in view, unless the reader has scrolled up.
    private func syncFollowing() {
        let now = follow.follows(distance: content.maxY - viewport)
        if following != now { following = now }
    }

    private func follow(_ proxy: ScrollViewProxy) {
        if following { scrollToEnd(proxy) }
    }

    /// Scrolls after the current update, once new rows have been laid out.
    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool = true) {
        Task { @MainActor in
            if animated {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(TranscriptView.end, anchor: .bottom) }
            } else {
                proxy.scrollTo(TranscriptView.end, anchor: .bottom)
            }
        }
    }
}

/// Sets `touching` while the reader scrolls by hand. Before iOS 18 there's no
/// way to tell, so it stays false and following goes by position alone.
private struct TracksTouchScrolling: ViewModifier {
    @Binding var touching: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                touching = phase == .interacting || phase == .decelerating
            }
        } else {
            content
        }
    }
}

/// Opens at the newest line. On iOS 18 and later the anchor applies only to the
/// first position, so content growing below never moves what you're reading.
private struct OpensAtBottom: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.defaultScrollAnchor(.bottom, for: .initialOffset)
        } else {
            content.defaultScrollAnchor(.bottom)
        }
    }
}

/// "<buddy> is pondering..." while a reply runs. As the only reader of the
/// status here, it's the only row that redraws when a reply starts or ends.
private struct TypingRow: View {
    let chat: String
    let name: String
    let scroll: () -> Void
    private var link = PhoneLink.shared

    init(chat: String, name: String, scroll: @escaping () -> Void) {
        self.chat = chat
        self.name = name
        self.scroll = scroll
    }

    var body: some View {
        if let s = link.status[chat], s.busy {
            ActivityText("\(name) is \(s.verb.isEmpty ? "typing" : s.verb)", scroll: scroll)
        }
    }
}

/// Find in Chat: a search field with the match count, arrows and Done, in a solid strip.
/// Return goes to the next match.
private struct FindBar: View {
    @Binding var text: String
    let position: Int?
    let count: Int
    let tint: Tint
    let move: (Int) -> Void
    let close: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find in chat", text: $text)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { move(1); focused = true }
                if !text.isEmpty {
                    Text(position.map { "\($0 + 1) of \(count)" } ?? "Not found")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Button { move(-1) } label: { Image(systemName: "chevron.up").frame(width: 28, height: 32) }
                .disabled(count == 0)
                .accessibilityLabel("Previous Match")
            Button { move(1) } label: { Image(systemName: "chevron.down").frame(width: 28, height: 32) }
                .disabled(count == 0)
                .accessibilityLabel("Next Match")
            Button("Done", action: close).fontWeight(.semibold)
        }
        .tint(tint.color)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
        .overlay(alignment: .bottom) { Rectangle().fill(tint.border).frame(height: 0.5) }
        .onAppear { focused = true }
    }
}

/// "<buddy> has 2 background tasks running" while helpers or background commands work,
/// and "answering you on the side" while a copy of the chat answers a message sent
/// mid-reply. Tap either to see more.
private struct HelpersRow: View {
    let chat: String
    let name: String
    let scroll: () -> Void
    private var link = PhoneLink.shared
    @State private var open = false

    init(chat: String, name: String, scroll: @escaping () -> Void) {
        self.chat = chat
        self.name = name
        self.scroll = scroll
    }

    var body: some View {
        let helpers = link.status[chat]?.helpers ?? []
        let side = link.status[chat]?.sideAnswers ?? 0
        if !helpers.isEmpty || side > 0 {
            Button { open.toggle() } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if !helpers.isEmpty {
                        let n = helpers.count
                        ActivityText("\(name) has \(n) background task\(n == 1 ? "" : "s") running", scroll: scroll)
                    }
                    if side > 0 { ActivityText("\(name) is answering you on the side", scroll: scroll) }
                    if open {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(helpers.enumerated()), id: \.offset) { _, h in
                                Text("• " + h)
                            }
                            if side > 0 { Text("Your message didn't stop the work. A copy of this chat is answering it.") }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .minimumScaleFactor(0.75)
            .animation(.smooth(duration: 0.2), value: open)
            .onChange(of: open) { scroll() }
            .accessibilityHint(open ? "Hides the details" : "Shows what each one is doing")
        }
    }
}

/// One transcript line in the "Name: text" style, with any choice card under it.
/// Equatable, so SwiftUI skips lines that haven't changed.
private struct LineView: View, Equatable {
    let line: Wire.Line
    let chat: String
    let me: String
    let myTint: Tint
    let buddy: String
    let tint: Tint
    /// Find's search text, marked wherever it appears in this line.
    var highlight: String? = nil
    /// This line holds the selected match.
    var selected = false

    var body: some View {
        content
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.yellow.opacity(0.18)).padding(-4)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch line.kind {
        case .me:
            message(head(me, myTint.color) + Found.marked(AttributedString(line.text), highlight))
        case .agent:
            VStack(alignment: .leading, spacing: 8) {
                if !line.text.isEmpty {
                    MessageBody(blocks: MessageCache.blocks(line), head: head(buddy, tint.color), tint: tint,
                                highlight: highlight)
                        .contextMenu { copyButton }
                }
                if let c = line.choices {
                    ChoiceCard(choices: c, answered: line.answered == true, tint: tint) { answer in
                        PhoneLink.shared.send(answer, to: chat)
                    }
                }
                if let offer = line.split {
                    ChoiceCard(choices: offer.question, answered: line.answered == true, tint: tint) { option in
                        if option == SplitOffer.startOption {
                            PhoneLink.shared.acceptSplit(line.id, in: chat)
                        } else {
                            PhoneLink.shared.send(SplitOffer.keepAnswer, to: chat)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .step, .system:
            Text(Found.marked(AttributedString(line.text), highlight))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .contextMenu { copyButton }
        case .error:
            Label { Text(Found.marked(AttributedString(line.text), highlight)) } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
                .font(.footnote)
                .foregroundStyle(.red)
                .contextMenu { copyButton }
        }
    }

    private func head(_ name: String, _ color: Color) -> AttributedString {
        var h = AttributedString(name + ": ")
        h.inlinePresentationIntent = .stronglyEmphasized
        h.foregroundColor = color
        return h
    }

    private func message(_ s: AttributedString) -> some View {
        Text(s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .contextMenu { copyButton }
    }

    private var copyButton: some View {
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = line.text }
    }
}

/// Marks Find's matches in text.
private enum Found {
    static let color = Color.yellow.opacity(0.6)

    static func marked(_ s: AttributedString, _ query: String?) -> AttributedString {
        guard let query, !query.isEmpty else { return s }
        let plain = String(s.characters)
        var out = s
        for r in TextSearch.ranges(of: query, in: plain) {
            let lo = out.characters.index(out.characters.startIndex, offsetBy: plain.distance(from: plain.startIndex, to: r.lowerBound))
            let hi = out.characters.index(lo, offsetBy: plain.distance(from: r.lowerBound, to: r.upperBound))
            out[lo..<hi].backgroundColor = color
        }
        return out
    }
}

/// Parsed Markdown per line, so a message is parsed once rather than on every update.
@MainActor
private enum MessageCache {
    private static var cache: [String: (source: String, blocks: [MarkdownBlock])] = [:]

    static func blocks(_ line: Wire.Line) -> [MarkdownBlock] {
        if let hit = cache[line.id], hit.source == line.text { return hit.blocks }
        let blocks = MarkdownBlock.parse(line.text).map(styled)
        cache[line.id] = (line.text, blocks)
        return blocks
    }

    /// The text a line shows, for Find: agent Markdown as read rather than its
    /// source, plus any question card.
    static func searchable(_ line: Wire.Line) -> String {
        var parts: [String] = []
        if line.kind == .agent {
            for block in blocks(line) {
                switch block {
                case .paragraph(let a), .heading(_, let a), .item(_, _, let a), .quote(let a): parts.append(String(a.characters))
                case .code(let c): parts.append(c)
                case .table(let rows): parts += rows.flatMap { $0.map { String($0.characters) } }
                case .rule: break
                }
            }
        } else {
            parts.append(line.text)
        }
        for c in [line.choices, line.split?.question].compactMap({ $0 }) { parts += [c.question] + c.options }
        return parts.joined(separator: "\n")
    }

    /// Gives inline code a soft background.
    private static func styled(_ block: MarkdownBlock) -> MarkdownBlock {
        func code(_ s: AttributedString) -> AttributedString {
            var s = s
            for run in s.runs where run.inlinePresentationIntent?.contains(.code) == true {
                s[run.range].backgroundColor = Color.primary.opacity(0.08)
            }
            return s
        }
        switch block {
        case .paragraph(let s): return .paragraph(code(s))
        case .heading(let l, let s): return .heading(level: l, code(s))
        case .item(let m, let d, let s): return .item(marker: m, depth: d, code(s))
        case .quote(let s): return .quote(code(s))
        case .table(let rows): return .table(rows.map { $0.map(code) })
        case .code, .rule: return block
        }
    }
}

/// An agent message: Markdown blocks, with the screen name leading the first one.
private struct MessageBody: View {
    let blocks: [MarkdownBlock]
    let head: AttributedString
    let tint: Tint
    /// Find's search text, marked wherever it appears.
    var highlight: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !startsWithText { Text(head) }
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                view(block, first: i == 0)
            }
        }
        .tint(tint.color)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func mark(_ s: AttributedString) -> AttributedString { Found.marked(s, highlight) }

    private var startsWithText: Bool {
        if case .paragraph = blocks.first { true } else { false }
    }

    @ViewBuilder
    private func view(_ block: MarkdownBlock, first: Bool) -> some View {
        switch block {
        case .paragraph(let s):
            Text(first ? head + mark(s) : mark(s))
        case .heading(let level, let s):
            Text(mark(s)).font(level <= 1 ? .title3.bold() : level == 2 ? .headline : .subheadline.bold())
                .padding(.top, 2)
        case .item(let marker, let depth, let s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 14, alignment: .trailing)
                Text(mark(s))
            }
            .padding(.leading, CGFloat(depth) * 16)
        case .quote(let s):
            Text(mark(s))
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Capsule().fill(tint.color.opacity(0.6)).frame(width: 3) }
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(mark(AttributedString(code)))
                    .font(.system(.footnote, design: .monospaced))
                    .fixedSize()
                    .padding(10)
            }
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .rule:
            Divider().padding(.vertical, 2)
        case .table(let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(mark(cell)).fontWeight(r == 0 ? .semibold : nil)
                            }
                        }
                        if r == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                    }
                }
                .font(.subheadline)
                .padding(10)
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

// MARK: Cards

/// A question from the agent: one button per option, or checkboxes plus Send.
/// Stays tappable while the agent works; the answer goes out like any message.
private struct ChoiceCard: View {
    let choices: Choices
    let answered: Bool
    let tint: Tint
    /// Gets the answer: the picked option, or the ticked ones joined.
    let answer: (String) -> Void
    @State private var picks: Set<String> = []
    @State private var taps = 0

    var body: some View {
        let enabled = !answered
        VStack(alignment: .leading, spacing: 8) {
            if !choices.question.isEmpty {
                Text(choices.question).font(.body.weight(.semibold))
            }
            ForEach(choices.options, id: \.self) { option in
                if choices.multiple {
                    let on = picks.contains(option)
                    ChoiceOption(title: option, checked: on, tint: tint) {
                        taps += 1
                        if on { picks.remove(option) } else { picks.insert(option) }
                    }
                } else {
                    ChoiceOption(title: option, checked: nil, tint: tint) {
                        taps += 1
                        answer(Choices.answer(option))
                    }
                }
            }
            .disabled(!enabled)
            footer
        }
        .padding(12)
        .frame(maxWidth: 440, alignment: .leading)
        .background(tint.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.border))
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    @ViewBuilder
    private var footer: some View {
        if answered {
            Label("Answered", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if choices.multiple {
            HStack {
                Text("Pick any, or type your own answer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Send") {
                    taps += 1
                    answer(choices.answer(picks: picks))
                }
                .buttonStyle(.borderedProminent)
                .tint(tint.color)
                .disabled(picks.isEmpty)
            }
        } else {
            Text("Or type your own answer.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// One answer row in a `ChoiceCard`. `checked` is nil for single choice.
private struct ChoiceOption: View {
    let title: String
    let checked: Bool?
    let tint: Tint
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let checked {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(checked ? tint.color : .secondary)
                        .imageScale(.large)
                }
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(OptionStyle(checked: checked == true, tint: tint))
        .accessibilityAddTraits(checked == true ? .isSelected : [])
    }
}

/// The fill behind a `ChoiceOption`: darker while pressed, tinted when ticked.
private struct OptionStyle: ButtonStyle {
    let checked: Bool
    let tint: Tint
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = checked ? tint.color.opacity(configuration.isPressed ? 0.32 : 0.18)
            : Color.primary.opacity(configuration.isPressed ? 0.14 : 0.06)
        configuration.label
            .foregroundStyle(Color.primary.opacity(isEnabled ? 1 : 0.45))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: Composer

/// The message box and Send, in the buddy's color over your own drifting wallpaper. Send becomes
/// Stop while a reply runs and the box is empty, and is off while the chat is open
/// elsewhere. Long pastes stand in the box as a short placeholder, and an empty box
/// offers your earlier messages to send again.
private struct Composer: View {
    let chat: String
    @Binding var composing: Bool
    private var link = PhoneLink.shared
    @State private var draft = ""
    @FocusState private var focused: Bool
    @State private var sends = 0
    /// The last send couldn't go out or be held, so the draft stayed.
    @State private var unsent = false
    /// Photos and files waiting to go with the next message.
    @State private var attachments: [PendingAttachment] = []
    /// Adding the last pick would have gone over `Wire.Attachment.maxTotal`.
    @State private var tooBig = false
    /// Long pastes, shown in the box as placeholders and put back in full on send.
    @State private var pasted = PastedText()
    /// Earlier messages to recall, gathered on first use.
    @State private var recall: InputHistory?
    /// A draft set here rather than typed or pasted, so it isn't taken for a paste.
    @State private var placed: String?

    init(chat: String, composing: Binding<Bool>) {
        self.chat = chat
        _composing = composing
    }

    var body: some View {
        let tint = link.buddy(chat)?.look ?? Tint.all[0]
        let held = link.outbox.count { $0.chat == chat }
        VStack(spacing: 6) {
            if let note = note(held: held) {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
            if !attachments.isEmpty {
                AttachmentChips(items: attachments) { item in attachments.removeAll { $0 == item } }
            }
            recallChips(tint)
            field(tint)
        }
        .animation(.smooth(duration: 0.2), value: held)
        .animation(.smooth(duration: 0.2), value: attachments)
        .animation(.smooth(duration: 0.2), value: unsent)
        .animation(.smooth(duration: 0.2), value: focused && draft.isEmpty)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(tint.body.ignoresSafeArea(edges: .bottom))
        .sensoryFeedback(.impact(weight: .light), trigger: sends)
        .onChange(of: focused) { composing = focused }
        .onChange(of: draft) { old, new in
            unsent = false
            shortenPaste(from: old, to: new)
        }
        .onChange(of: attachments) { unsent = false }
        #if DEBUG
        // In demo mode, for screenshots: `-samplePicks YES` starts with a photo and a file waiting,
        // `-compose YES` focuses the box, and `-samplePaste YES` pastes a long log.
        .onAppear {
            let d = UserDefaults.standard
            guard d.bool(forKey: "demo") else { return }
            if d.bool(forKey: "samplePicks"), attachments.isEmpty { add(Sample.picks) }
            if d.bool(forKey: "compose") { focused = true }
            if d.bool(forKey: "samplePaste") {
                draft = "Here's the log: " + (1...40).map { "line \($0): upload retry ok" }.joined(separator: "\n")
            }
        }
        #endif
    }

    /// Adds picks, leaving out any that would take the message over the size limit.
    private func add(_ picks: [PendingAttachment]) {
        tooBig = false
        var total = attachments.reduce(0) { $0 + $1.file.data.count }
        for p in picks {
            guard total + p.file.data.count <= Wire.Attachment.maxTotal else { tooBig = true; continue }
            total += p.file.data.count
            attachments.append(p)
        }
    }

    /// Why messages aren't going out right now, if they aren't.
    private func note(held: Int) -> String? {
        if tooBig { return "That's too big. Photos and files can add up to \(Wire.Attachment.maxTotal >> 20) MB per message." }
        if unsent, !attachments.isEmpty { return "Not connected. Photos and files send once your Mac is back." }
        if unsent, !pasted.isEmpty { return "Not connected. Long pastes send once your Mac is back." }
        if unsent { return "Not connected, and too many messages are waiting. Try again once your Mac is back." }
        if held == 1 { return "Not connected. Your message will send when your Mac is back." }
        if held > 1 { return "Not connected. \(held) messages will send when your Mac is back." }
        return nil
    }

    /// While the box is focused and empty, or shows a recalled message: steps through
    /// your earlier messages in this chat, newest first.
    @ViewBuilder
    private func recallChips(_ tint: Tint) -> some View {
        let browsing = !draft.isEmpty && recall?.browsing(draft) == true && attachments.isEmpty
        if focused, draft.isEmpty && attachments.isEmpty || browsing,
           link.lines[chat]?.contains(where: { $0.kind == .me }) == true {
            HStack(spacing: 8) {
                if browsing {
                    chip("Earlier", "arrow.up", tint) { step(older: true) }
                    chip("Later", "arrow.down", tint) { step(older: false) }
                } else {
                    chip("Last message", "arrow.up", tint) { step(older: true) }
                }
                Spacer()
            }
            .transition(.opacity)
        }
    }

    private func chip(_ title: String, _ icon: String, _ tint: Tint, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(tint.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(tint.border))
        }
        .buttonStyle(.plain)
    }

    /// Puts the earlier or later message in the box; past the newest, an empty box.
    private func step(older: Bool) {
        var history = recall ?? InputHistory((link.lines[chat] ?? []).filter { $0.kind == .me }.map {
            $0.text.components(separatedBy: "\n\nAttached:\n")[0]
        })
        let text = older ? history.older(draft: draft) : history.newer(draft: draft)
        recall = history
        guard let text else { return }
        placed = text
        draft = text
    }

    /// A long paste becomes a placeholder in the box. SwiftUI doesn't report pastes,
    /// so any one change that inserts long text counts as one.
    private func shortenPaste(from old: String, to new: String) {
        if let p = placed {
            placed = nil
            if p == new { return }
        }
        guard new.count > old.count else { return }
        let o = Array(old), n = Array(new)
        var head = 0
        while head < o.count, o[head] == n[head] { head += 1 }
        var tail = 0
        while tail < o.count - head, o[o.count - 1 - tail] == n[n.count - 1 - tail] { tail += 1 }
        let inserted = String(n[head..<(n.count - tail)])
        guard PastedText.isLong(inserted) else { return }
        let shortened = String(n[..<head]) + pasted.placeholder(for: inserted) + String(n[(n.count - tail)...])
        placed = shortened
        draft = shortened
    }

    private func field(_ tint: Tint) -> some View {
        let busy = link.status[chat]?.busy == true
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty
        let stop = busy && empty
        let readOnly = link.buddy(chat).map { $0.elsewhere == true || $0.signedOut == true } ?? false
        let canSend = !empty && !readOnly
        return HStack(alignment: .bottom, spacing: 10) {
            if link.canAttach { AttachButton(tint: tint, add: add) }
            TextField("Message \(link.buddy(chat)?.screenName ?? "")", text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(tint.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(tint.border))
            Button {
                if stop {
                    link.stop(chat)
                } else if canSend {
                    let text = pasted.expand(draft)
                    // The line keeps the short placeholders; the agent gets the full text.
                    unsent = !link.send(text, shown: text == draft ? nil : draft, files: attachments.map(\.file), to: chat)
                    guard !unsent else { return }
                    sends += 1
                    draft = ""
                    attachments = []
                    tooBig = false
                    pasted = PastedText()
                    recall = nil
                }
            } label: {
                Group {
                    if let i = IconCatalog.image(stop ? "stop_button" : "play_button") {
                        Image(platformImage: i).renderingMode(.template).resizable().interpolation(.high).scaledToFit()
                            .foregroundStyle(.primary)
                    } else {
                        Image(systemName: stop ? "stop.fill" : "arrow.up.circle.fill").resizable().scaledToFit()
                    }
                }
                .frame(width: 42, height: 42)
                .opacity(stop || canSend ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!stop && !canSend)
            .accessibilityLabel(stop ? "Stop" : "Send")
        }
    }
}
