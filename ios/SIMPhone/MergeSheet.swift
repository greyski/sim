import SIMCore
import SwiftUI

/// Merge Chats: tick chats on one topic, pick the buddy to keep, and merge.
/// The Mac summarizes the others into its chat, then moves them to the Trash.
struct MergeSheet: View {
    private var link = PhoneLink.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picks: MergePicks
    @State private var search = ""

    /// `preselected` is ticked when the sheet opens (a group's members, a buddy, or none).
    init(preselected: [String]) {
        _picks = State(initialValue: MergePicks(preselected: preselected))
    }

    var body: some View {
        let accent = Tint.coral.color
        let shown = link.groups.flatMap(\.buddies)
            .filter { picks.shows($0.id, title: $0.title, name: $0.screenName, query: search) }
        let kept = picks.keep.flatMap(link.buddy)
        NavigationStack {
            List {
                Section {
                    ForEach(shown) { b in
                        MergeRow(name: b.screenName, detail: b.title, picked: picks.picked.contains(b.id),
                                 kept: picks.keep == b.id, accent: accent,
                                 toggle: { picks.toggle(b.id, suggest: firstInList) }, choose: { picks.choose(b.id) }) {
                            BuddyIcon(icon: b.icon, tint: b.look, size: 34)
                        }
                        // A bordered Keep button is easier to hit than the Mac's plain one.
                        .buttonStyle(.bordered)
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
                    Button(picks.buttonTitle(keptName: kept?.screenName)) { merge() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!picks.ready || kept == nil)
                }
            }
        }
        .tint(accent)
        .onAppear { picks.suggest(firstInList) }
    }

    /// Suggests keeping the first ticked chat in list order.
    private func firstInList(_ ids: Set<String>) -> String? {
        link.groups.flatMap(\.buddies).first { ids.contains($0.id) }?.id
    }

    private func merge() {
        guard let k = picks.keep else { return }
        link.merge(keep: k, others: picks.others)
        dismiss()
    }
}
