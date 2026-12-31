import SwiftUI

/// The chats ticked in Merge Chats and the one the others merge into. Until the person
/// chooses, the kept chat follows a suggestion as chats are ticked.
public struct MergePicks: Equatable, Sendable {
    public private(set) var picked: Set<String>
    public private(set) var keep: String?
    /// The person chose `keep` themselves.
    private var chosen = false

    public init(preselected: [String]) { picked = Set(preselected) }

    /// Re-suggests the kept chat unless the person chose one.
    public mutating func suggest(_ pick: (Set<String>) -> String?) {
        guard !chosen || keep == nil else { return }
        keep = pick(picked)
    }

    public mutating func toggle(_ id: String, suggest pick: (Set<String>) -> String?) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
        if keep == id && !picked.contains(id) { keep = nil; chosen = false }
        suggest(pick)
    }

    public mutating func choose(_ id: String) {
        keep = id
        chosen = true
    }

    /// Ticked chats always show; others when their title or screen name matches `query`.
    public func shows(_ id: String, title: String, name: String?, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return picked.contains(id) || q.isEmpty || title.lowercased().contains(q)
            || (name?.lowercased().contains(q) ?? false)
    }

    public var ready: Bool { picked.count >= 2 && keep != nil }

    /// The chats merged into `keep`, in a stable order.
    public var others: [String] { picked.filter { $0 != keep }.sorted() }

    /// "Merge", or "Merge 2 into ScriptGoblin" once there's something to merge.
    public func buttonTitle(keptName: String?) -> String {
        picked.count < 2 ? "Merge" : "Merge \(picked.count - 1) into \(keptName ?? "…")"
    }
}

/// One chat in Merge Chats: a checkbox, the chat's name, and a Keep button once ticked.
/// The Keep button takes the surrounding button style.
public struct MergeRow<Icon: View>: View {
    let name: String
    let detail: String?
    let picked: Bool
    let kept: Bool
    let accent: Color
    let ink: Color
    let toggle: () -> Void
    let choose: () -> Void
    let icon: Icon

    public init(name: String, detail: String?, picked: Bool, kept: Bool, accent: Color, ink: Color = Design.ink,
                toggle: @escaping () -> Void, choose: @escaping () -> Void, @ViewBuilder icon: () -> Icon) {
        self.name = name
        self.detail = detail
        self.picked = picked
        self.kept = kept
        self.accent = accent
        self.ink = ink
        self.toggle = toggle
        self.choose = choose
        self.icon = icon()
    }

    public var body: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Checkbox(on: picked, tint: accent)
                    icon
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).foregroundStyle(ink).lineLimit(1)
                        if let detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(picked ? .isSelected : [])
            if picked {
                let hint = kept ? "The others merge into this buddy" : "Merge the others into this buddy"
                Button(action: choose) {
                    Label(kept ? "Keeping" : "Keep", systemImage: kept ? "star.fill" : "star")
                        .font(.caption)
                }
                .foregroundStyle(kept ? accent : .secondary)
                .help(hint)
                .accessibilityHint(hint)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(kept ? accent.opacity(0.12) : .clear))
    }
}

extension MergeRow where Icon == EmptyView {
    public init(name: String, detail: String?, picked: Bool, kept: Bool, accent: Color, ink: Color = Design.ink,
                toggle: @escaping () -> Void, choose: @escaping () -> Void) {
        self.init(name: name, detail: detail, picked: picked, kept: kept, accent: accent, ink: ink,
                  toggle: toggle, choose: choose) { EmptyView() }
    }
}
