import SwiftUI

/// Merge Chats: tick the chats on one topic, choose the buddy to keep, and
/// merge. The kept buddy defaults to the one talked to most (the largest
/// transcript) until the person picks another. Progress and problems come
/// from `Merger`.
struct MergeSheet: View {
    /// Chats ticked when the sheet opens (a group's members, or none).
    let preselected: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var keep: String?
    @State private var keepChosen = false
    @State private var search = ""
    @State private var problem: String?
    private var merger = Merger.shared

    init(preselected: [String]) {
        self.preselected = preselected
        _picked = State(initialValue: Set(preselected))
    }

    var body: some View {
        let state = AppState.shared
        let names = ScreenNameBook.shared.names
        let all = state.buddies.sorted { $0.modified > $1.modified }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = all.filter { b in
            picked.contains(b.id) || q.isEmpty || b.title.lowercased().contains(q)
                || (names[b.id]?.lowercased().contains(q) ?? false)
        }
        let kept = keep.flatMap { state.buddy($0) }
        let running = merger.step != nil

        VStack(alignment: .leading, spacing: 10) {
            Text("Merge Chats").font(.headline)
            Text("Tick chats on the same topic and choose the buddy to keep. The others are summarized into its chat, then moved to the Trash.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Search chats", text: $search)
                .textFieldStyle(.roundedBorder)
            FadingScrollView(fade: Classic.shared.on ? nil : Theme.body) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(shown) { b in
                        MergeRow(buddy: b, name: names[b.id], picked: picked.contains(b.id), kept: keep == b.id,
                                 toggle: { toggle(b.id) },
                                 choose: { keep = b.id; keepChosen = true })
                    }
                }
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
                Button(picked.count < 2 ? "Merge" : "Merge \(picked.count - 1) into \(kept.map { names[$0.id] ?? $0.title } ?? "…")") {
                    merge()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(running || picked.count < 2 || kept == nil)
            }
        }
        .padding(18)
        .frame(width: 440, height: 520)
        .background(Theme.body)
        .tint(Theme.select)
        .onAppear(perform: pickKeep)
        .interactiveDismissDisabled(running)
    }

    private func toggle(_ id: String) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
        if keep == id && !picked.contains(id) { keep = nil; keepChosen = false }
        pickKeep()
    }

    /// Unless the person chose one, keeps the ticked chat with the largest transcript.
    private func pickKeep() {
        guard !keepChosen || keep == nil else { return }
        let state = AppState.shared
        keep = picked.compactMap { state.buddy($0) }
            .max { MergeSheet.size($0) < MergeSheet.size($1) }?.id
    }

    private static func size(_ b: Buddy) -> Int {
        (try? b.path.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private func merge() {
        let state = AppState.shared
        guard let keepId = keep, let kept = state.buddy(keepId) else { return }
        let others = picked.filter { $0 != keepId }.compactMap { state.buddy($0) }
        problem = nil
        Task {
            if let p = await merger.merge(keep: kept, others: others) { problem = p } else { dismiss() }
        }
    }
}

/// One chat in the merge list: a checkbox, its screen name and title, and,
/// once ticked, a Keep button marking the buddy the others merge into.
private struct MergeRow: View {
    let buddy: Buddy
    let name: String?
    let picked: Bool
    let kept: Bool
    let toggle: () -> Void
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Image(systemName: picked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(picked ? Theme.select : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name ?? buddy.title).foregroundStyle(Theme.ink).lineLimit(1)
                        if name != nil {
                            Text(buddy.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if picked {
                Button(action: choose) {
                    Label(kept ? "Keeping" : "Keep", systemImage: kept ? "star.fill" : "star")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(kept ? Theme.select : .secondary)
                .help(kept ? "The others merge into this buddy" : "Merge the others into this buddy")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(kept ? Theme.select.opacity(0.12) : .clear))
    }
}
