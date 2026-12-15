import SIMCore
import SwiftUI

/// Merge Chats: tick chats on one topic, pick the buddy to keep, and merge.
/// The Mac summarizes the others into its chat, then moves them to the Trash.
struct MergeSheet: View {
    private var link = PhoneLink.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String>
    @State private var keep: String?
    @State private var search = ""

    /// `preselected` is ticked when the sheet opens (a group's members, a buddy, or none).
    init(preselected: [String]) {
        _picked = State(initialValue: Set(preselected))
        _keep = State(initialValue: preselected.first)
    }

    var body: some View {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = link.groups.flatMap(\.buddies).filter { b in
            picked.contains(b.id) || q.isEmpty || b.title.lowercased().contains(q)
                || b.screenName.lowercased().contains(q)
        }
        let kept = keep.flatMap(link.buddy)
        NavigationStack {
            List {
                Section {
                    ForEach(shown) { b in
                        MergeRow(buddy: b, picked: picked.contains(b.id), kept: keep == b.id,
                                 toggle: { toggle(b.id) }, choose: { keep = b.id })
                    }
                } header: {
                    Text("Tick chats on the same topic and choose the buddy to keep. The others are summarized into its chat, then moved to the Trash.")
                        .textCase(nil)
                }
            }
            .searchable(text: $search, prompt: "Search chats")
            .navigationTitle("Merge Chats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(picked.count < 2 ? "Merge" : "Merge \(picked.count - 1) into \(kept?.screenName ?? "…")") {
                        merge()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(picked.count < 2 || kept == nil)
                }
            }
        }
        .tint(link.profile.tint.color)
    }

    private func toggle(_ id: String) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
        if let k = keep, !picked.contains(k) { keep = nil }
        // Until one is chosen, keeps the first ticked chat in list order.
        if keep == nil { keep = link.groups.flatMap(\.buddies).first { picked.contains($0.id) }?.id }
    }

    private func merge() {
        guard let k = keep else { return }
        link.merge(keep: k, others: picked.filter { $0 != k }.sorted())
        dismiss()
    }
}

/// One chat in the merge list, with a Keep button once ticked.
private struct MergeRow: View {
    let buddy: Wire.Buddy
    let picked: Bool
    let kept: Bool
    let toggle: () -> Void
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(picked ? Color.accentColor : Color.secondary)
                    BuddyIcon(icon: buddy.icon, tint: buddy.look, size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(buddy.screenName).foregroundStyle(.primary).lineLimit(1)
                        Text(buddy.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(picked ? .isSelected : [])
            if picked {
                Button(action: choose) {
                    Label(kept ? "Keeping" : "Keep", systemImage: kept ? "star.fill" : "star")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .foregroundStyle(kept ? Color.accentColor : .secondary)
                .accessibilityHint(kept ? "The others merge into this buddy" : "Merge the others into this buddy")
            }
        }
        .listRowBackground(kept ? Color.accentColor.opacity(0.12) : nil)
    }
}
