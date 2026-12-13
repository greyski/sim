import SwiftUI
import SIMCore

/// One buddy's chat: the transcript, a typing line while the agent works, and the composer.
struct ChatScreen: View {
    let chat: String
    private var link = PhoneLink.shared
    @State private var draft = ""
    @FocusState private var typing: Bool

    init(chat: String) { self.chat = chat }

    private var buddy: Wire.Buddy? { link.buddy(chat) }
    private var tint: Tint { buddy?.look ?? Tint.all[0] }
    private var status: Wire.Status? { link.status[chat] }

    var body: some View {
        VStack(spacing: 0) {
            transcript
            composer
        }
        .background(tint.body.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    BuddyIcon(icon: buddy?.icon ?? IconCatalog.robot, tint: tint, size: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(buddy?.screenName ?? "").font(.headline).foregroundStyle(tint.color)
                        if let t = buddy?.title { Text(t).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
            }
        }
        .onAppear { link.open(chat) }
        .onDisappear { link.close(chat) }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(link.lines[chat] ?? []) { line in
                        LineView(line: line, me: link.profile.name, buddy: buddy?.screenName ?? "", tint: tint)
                    }
                    if let s = status, s.busy {
                        Text("\(buddy?.screenName ?? "") is \(s.verb.isEmpty ? "typing" : s.verb)…")
                            .font(.subheadline.italic())
                            .foregroundStyle(.secondary)
                    }
                    Color.clear.frame(height: 4).id("end")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: link.lines[chat]?.count) { scrollToEnd(proxy) }
            .onChange(of: status?.busy) { scrollToEnd(proxy) }
            .onChange(of: typing) { if typing { scrollToEnd(proxy) } }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        Task { @MainActor in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) } }
    }

    private var composer: some View {
        let me = WallColors.tint(link.profile.wallColor)
        let busy = status?.busy == true
        return HStack(alignment: .bottom, spacing: 10) {
            TextField("Message \(buddy?.screenName ?? "")", text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .focused($typing)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(me.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(me.border))
            Button {
                if busy && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    link.stop(chat)
                } else {
                    link.send(draft, to: chat)
                    draft = ""
                }
            } label: {
                let stop = busy && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Group {
                    if let i = Art.image(stop ? "stop" : "send") {
                        i.resizable().interpolation(.high).scaledToFit()
                    } else {
                        Image(systemName: stop ? "stop.fill" : "arrow.up.circle.fill").resizable().scaledToFit()
                    }
                }
                .frame(width: 42, height: 42)
                .opacity(!busy && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(busy ? "Stop" : "Send")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            Wallpaper(motif: link.profile.wallMotif, hue: WallColors.hue(link.profile.wallColor))
                .opacity(0.9)
                .ignoresSafeArea(edges: .bottom)
        }
    }
}

/// One transcript line in the "Name: text" style.
private struct LineView: View {
    let line: Wire.Line
    let me: String
    let buddy: String
    let tint: Tint

    var body: some View {
        switch line.kind {
        case .me:
            named(me, Art.me)
        case .agent:
            named(buddy, tint.color)
        case .step:
            Label(line.text, systemImage: "gearshape")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .system:
            Text(line.text).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        case .error:
            Text(line.text).font(.footnote).foregroundStyle(.red)
        }
    }

    private func named(_ name: String, _ color: Color) -> some View {
        (Text("\(name): ").bold().foregroundColor(color) + Text(line.text))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
