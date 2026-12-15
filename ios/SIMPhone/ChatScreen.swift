import SwiftUI
import SIMCore

/// One buddy's chat: a header band with the buddy's icon over its wallpaper,
/// the transcript, and the composer over your own wallpaper.
struct ChatScreen: View {
    let chat: String
    private var link = PhoneLink.shared
    @State private var composing = false

    init(chat: String) { self.chat = chat }

    var body: some View {
        let buddy = link.buddy(chat)
        let tint = buddy?.look ?? Tint.all[0]
        VStack(spacing: 0) {
            ChatHeader(chat: chat)
            if let usage = link.usage {
                UsageBars(limits: usage, tint: tint.color)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            }
            TranscriptView(chat: chat, composing: composing)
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
        .onAppear { link.open(chat) }
        .onDisappear { link.close(chat) }
    }
}

// MARK: Header

/// The buddy's icon over its tinted wallpaper, which drifts while the buddy works,
/// with what it's doing in a bubble beside it and its model in the corner.
private struct ChatHeader: View {
    let chat: String
    private var link = PhoneLink.shared

    init(chat: String) { self.chat = chat }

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
            ModelTag(chat: chat)
                .padding(.leading, 6)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .offset(y: 2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(height: 84)
        .frame(maxWidth: .infinity)
        .background {
            Wallpaper(motif: icon, hue: tint.hue, moving: link.status[chat]?.busy == true,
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

/// The model this buddy runs; tap to pick another.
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
                ForEach(AgentModel.all) { Text($0.label).tag($0.alias) }
            }
        } label: {
            HStack(spacing: 3) {
                Text(buddy?.model ?? "Default")
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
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
    private var link = PhoneLink.shared
    @State private var shown = TranscriptView.page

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

    init(chat: String, composing: Bool) {
        self.chat = chat
        self.composing = composing
    }

    var body: some View {
        let buddy = link.buddy(chat)
        let tint = buddy?.look ?? Tint.all[0]
        let lines = link.lines[chat]
        let all = (lines ?? []).filter { $0.kind != .step }
        let start = pinnedStart.map { min($0, all.count) } ?? max(0, all.count - shown)
        ScrollViewReader { proxy in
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
                                 buddy: buddy?.screenName ?? "", tint: tint)
                            .id(line.id)
                    }
                    TypingRow(chat: chat, name: buddy?.screenName ?? "") { follow(proxy) }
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
        }
    }

    private static let space = "transcript"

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

/// One transcript line in the "Name: text" style, with any choice card under it.
/// Equatable, so SwiftUI skips lines that haven't changed.
private struct LineView: View, Equatable {
    let line: Wire.Line
    let chat: String
    let me: String
    let myTint: Tint
    let buddy: String
    let tint: Tint

    var body: some View {
        switch line.kind {
        case .me:
            message(head(me, myTint.color) + AttributedString(line.text))
        case .agent:
            VStack(alignment: .leading, spacing: 8) {
                if !line.text.isEmpty {
                    MessageBody(blocks: MessageCache.blocks(line), head: head(buddy, tint.color), tint: tint)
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
            Text(line.text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .contextMenu { copyButton }
        case .error:
            Label(line.text, systemImage: "exclamationmark.triangle.fill")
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

    private var startsWithText: Bool {
        if case .paragraph = blocks.first { true } else { false }
    }

    @ViewBuilder
    private func view(_ block: MarkdownBlock, first: Bool) -> some View {
        switch block {
        case .paragraph(let s):
            Text(first ? head + s : s)
        case .heading(let level, let s):
            Text(s).font(level <= 1 ? .title3.bold() : level == 2 ? .headline : .subheadline.bold())
                .padding(.top, 2)
        case .item(let marker, let depth, let s):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 14, alignment: .trailing)
                Text(s)
            }
            .padding(.leading, CGFloat(depth) * 16)
        case .quote(let s):
            Text(s)
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Capsule().fill(tint.color.opacity(0.6)).frame(width: 3) }
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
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
                                Text(cell).fontWeight(r == 0 ? .semibold : nil)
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

/// The message box and Send, over your own drifting wallpaper. Send becomes
/// Stop while a reply runs and the box is empty.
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

    init(chat: String, composing: Binding<Bool>) {
        self.chat = chat
        _composing = composing
    }

    var body: some View {
        let me = link.profile.tint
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
            field(me)
        }
        .animation(.smooth(duration: 0.2), value: held)
        .animation(.smooth(duration: 0.2), value: attachments)
        .animation(.smooth(duration: 0.2), value: unsent)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            // Drifts while it's your turn.
            Wallpaper(motif: link.profile.wallMotif, hue: me.hue, moving: true)
                .opacity(0.9)
                .ignoresSafeArea(edges: .bottom)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: sends)
        .onChange(of: focused) { composing = focused }
        .onChange(of: draft) { unsent = false }
        .onChange(of: attachments) { unsent = false }
        #if DEBUG
        // `-samplePicks YES` in demo mode starts with a photo and a file waiting (for screenshots).
        .onAppear {
            if UserDefaults.standard.bool(forKey: "demo"), UserDefaults.standard.bool(forKey: "samplePicks"), attachments.isEmpty {
                add(Sample.picks)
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
        if unsent { return "Not connected, and too many messages are waiting. Try again once your Mac is back." }
        if held == 1 { return "Not connected. Your message will send when your Mac is back." }
        if held > 1 { return "Not connected. \(held) messages will send when your Mac is back." }
        return nil
    }

    private func field(_ me: Tint) -> some View {
        let busy = link.status[chat]?.busy == true
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty
        let stop = busy && empty
        return HStack(alignment: .bottom, spacing: 10) {
            if link.canAttach { AttachButton(tint: me, add: add) }
            TextField("Message \(link.buddy(chat)?.screenName ?? "")", text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(me.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(me.border))
            Button {
                if stop {
                    link.stop(chat)
                } else if !empty {
                    unsent = !link.send(draft, shown: nil, files: attachments.map(\.file), to: chat)
                    guard !unsent else { return }
                    sends += 1
                    draft = ""
                    attachments = []
                    tooBig = false
                }
            } label: {
                Group {
                    if let i = Art.image(stop ? "stop" : "send") {
                        i.resizable().interpolation(.high).scaledToFit()
                    } else {
                        Image(systemName: stop ? "stop.fill" : "arrow.up.circle.fill").resizable().scaledToFit()
                    }
                }
                .frame(width: 42, height: 42)
                .opacity(!busy && empty ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(stop ? "Stop" : "Send")
        }
    }
}
