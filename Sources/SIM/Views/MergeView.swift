import SwiftUI

/// The Merge Chats window, showing the latest request; a new request starts it fresh.
struct MergeWindow: View {
    @MainActor @Observable final class Requests {
        static let shared = Requests()
        var current = MergeRequest(preselected: [])
    }

    private var requests = Requests.shared

    var body: some View {
        MergeView(preselected: requests.current.preselected)
            .id(requests.current.id)
            .navigationTitle("Merge Chats")
            .simWindow(.utility, filled: false)
    }
}

/// Merge Chats: tick chats on one topic, pick the buddy to keep, and merge.
struct MergeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var picks: MergePicks
    @State private var search = ""
    @State private var problem: String?
    private var merger = Merger.shared

    /// `preselected` is ticked when the window opens (a group's members, or none).
    init(preselected: [String]) {
        _picks = State(initialValue: MergePicks(preselected: preselected))
    }

    var body: some View {
        let state = AppState.shared
        let names = ScreenNameBook.shared.names
        let shown = state.buddies.sorted { $0.modified > $1.modified }
            .filter { picks.shows($0.id, title: $0.title, name: names[$0.id], query: search) }
        let kept = picks.keep.flatMap { state.buddy($0) }
        let running = merger.step != nil

        VStack(alignment: .leading, spacing: 10) {
            Text("Tick chats on the same topic and choose the buddy to keep. The others are summarized into its chat, then moved to the Trash.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Search chats", text: $search)
                .textFieldStyle(.roundedBorder)
            FadingScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(shown) { b in
                        let name = names[b.id]
                        MergeRow(name: name ?? b.title, detail: name == nil ? nil : b.title,
                                 picked: picks.picked.contains(b.id), kept: picks.keep == b.id,
                                 accent: Theme.select, ink: Theme.ink,
                                 toggle: { picks.toggle(b.id, suggest: MergeView.largest) },
                                 choose: { picks.choose(b.id) })
                    }
                }
                .buttonStyle(.borderless)
                .padding(.vertical, 4)
            }
            .frame(minHeight: 220)
            if let step = merger.step {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(step).font(.callout)
                }
            } else if let problem {
                Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .disabled(running)
                Button(picks.buttonTitle(keptName: kept.map { names[$0.id] ?? $0.title })) { merge() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(running || !picks.ready || kept == nil)
            }
        }
        .padding(18)
        .frame(width: 440, height: 520)
        .background(Theme.body)
        .tint(Theme.select)
        .onAppear { picks.suggest(MergeView.largest) }
        .interactiveDismissDisabled(running)
    }

    /// Suggests keeping the ticked chat with the largest transcript.
    private static func largest(_ ids: Set<String>) -> String? {
        let state = AppState.shared
        return ids.compactMap { state.buddy($0) }.max { size($0) < size($1) }?.id
    }

    private static func size(_ b: Buddy) -> Int {
        (try? b.path.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private func merge() {
        let state = AppState.shared
        guard let keepId = picks.keep, let kept = state.buddy(keepId) else { return }
        let others = picks.others.compactMap { state.buddy($0) }
        problem = nil
        Task {
            if let p = await merger.merge(keep: kept, others: others) { problem = p } else { dismiss() }
        }
    }
}
