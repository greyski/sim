import SwiftUI
import SIMCore

/// The Buddy List: chats grouped like on the Mac. Tap a buddy to open the chat.
struct BuddyListScreen: View {
    private var link = PhoneLink.shared
    @State private var collapsed: Set<String> = []
    /// `-open <chat>` at launch starts inside that chat (for screenshots).
    @State private var path: [String] = UserDefaults.standard.string(forKey: "open").map { [$0] } ?? []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(link.groups, id: \.name) { group in
                    Section {
                        if !collapsed.contains(group.name) {
                            ForEach(group.buddies) { b in
                                NavigationLink(value: b.id) { BuddyRow(buddy: b) }
                            }
                        }
                    } header: {
                        GroupHeader(name: group.name, count: group.buddies.filter(\.online).count,
                                    total: group.buddies.count, open: !collapsed.contains(group.name)) {
                            if collapsed.contains(group.name) { collapsed.remove(group.name) } else { collapsed.insert(group.name) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .top) {
                if let p = link.problem {
                    Label(p, systemImage: "wifi.exclamationmark")
                        .font(.footnote)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(.yellow.opacity(0.25))
                        .onTapGesture { link.resume() }
                }
            }
            .navigationTitle(link.profile.name)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { ChatScreen(chat: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Sign Off") { link.signOff() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    BuddyIcon(icon: link.profile.icon, tint: WallColors.tint(link.profile.wallColor), size: 30)
                }
            }
        }
    }
}

private struct GroupHeader: View {
    let name: String, count: Int, total: Int, open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .rotationEffect(.degrees(open ? 90 : 0))
                Text("\(name) (\(count)/\(total))")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(nil)
        }
        .buttonStyle(.plain)
    }
}

private struct BuddyRow: View {
    let buddy: Wire.Buddy

    var body: some View {
        HStack(spacing: 12) {
            BuddyIcon(icon: buddy.icon, tint: buddy.look, size: 40)
                .opacity(buddy.online ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 2) {
                Text(buddy.screenName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(buddy.online ? buddy.look.color : .secondary)
                Text(buddy.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if buddy.busy {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }
}
