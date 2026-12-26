import SwiftUI

/// One question about a buddy or group, asked in its own small window.
enum BuddyPrompt {
    case renameBuddy(Buddy)
    case renameGroup(String)
    /// Adds an empty group, or moves the buddy into the new one.
    case newGroup(Buddy?)
    case delete(Buddy, permanently: Bool)
    /// Saves what the chat decided to memory, then deletes it.
    case summaryDelete(Buddy)
    /// Why something couldn't be done.
    case problem(String)

    var title: String {
        switch self {
        case .renameBuddy: "Rename Buddy"
        case .renameGroup: "Rename Group"
        case .newGroup: "New Group"
        case .delete(_, let permanently): permanently ? "Delete Permanently" : "Delete Buddy"
        case .summaryDelete: "Delete Buddy"
        case .problem: "Can't Delete"
        }
    }
}

/// The prompt window's current question; asking again replaces it.
@MainActor
@Observable
final class Prompts {
    static let shared = Prompts()

    private(set) var current: (id: UUID, prompt: BuddyPrompt)?
    /// Opens the window; set by the Buddy List, which has the scene's `openWindow`.
    @ObservationIgnored var open: () -> Void = {}

    func show(_ prompt: BuddyPrompt) {
        current = (UUID(), prompt)
        open()
    }
}

/// The prompt window, showing the latest question fresh.
struct PromptWindow: View {
    private var prompts = Prompts.shared

    var body: some View {
        Group {
            if let c = prompts.current {
                PromptView(prompt: c.prompt).id(c.id)
            }
        }
        .navigationTitle(prompts.current?.prompt.title ?? "")
        .simWindow(.utility, filled: false)
    }
}

struct PromptView: View {
    let prompt: BuddyPrompt
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BuddyListUI.skipDeleteKey, store: Paths.defaults) private var skipDeleteConfirm = false
    @State private var name = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading).font(.headline).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let placeholder {
                TextField(placeholder, text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(confirm)
            }
            if case .summaryDelete = prompt {
                Toggle("Don't ask again", isOn: $skipDeleteConfirm).font(.callout)
            }
            if let problem {
                Text(problem).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if let action {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    if destructive {
                        Button(action, role: .destructive, action: confirm)
                    } else {
                        Button(action, action: confirm)
                            .keyboardShortcut(.defaultAction)
                            .disabled(placeholder != nil && name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else {
                    Button("OK", action: { dismiss() }).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(18)
        .frame(width: 340)
        .background(Theme.body)
        .tint(Theme.select)
        .onAppear {
            switch prompt {
            case .renameBuddy(let b): name = ScreenNameBook.shared.names[b.id] ?? ""
            case .renameGroup(let g): name = g
            default: break
            }
        }
    }

    private var heading: String {
        switch prompt {
        case .renameBuddy(let b): "Rename \(ScreenNameBook.shared.names[b.id] ?? b.title)"
        case .renameGroup(let g): "Rename \"\(g)\""
        case .newGroup: "New Group"
        case .delete(let b, let permanently): permanently ? "Permanently delete \"\(b.title)\"?" : "Delete \"\(b.title)\"?"
        case .summaryDelete(let b): "Delete \"\(b.title)\"?"
        case .problem: "Can't Delete"
        }
    }

    private var message: String? {
        switch prompt {
        case .renameBuddy: "3 to 16 letters, numbers or underscores."
        case .delete(_, true): "The conversation is erased right away. This can't be undone."
        case .delete(_, false): "The conversation moves to the Trash. You can put it back from there until you empty the Trash."
        case .summaryDelete: "Your buddy first saves what this chat decided and built to memory, so future chats in the same folder still know it. Then the conversation moves to the Trash."
        case .problem(let p): p
        default: nil
        }
    }

    private var placeholder: String? {
        switch prompt {
        case .renameBuddy: "Screen name"
        case .renameGroup, .newGroup: "Group name"
        default: nil
        }
    }

    /// The confirm button's title; nil for a notice with only OK.
    private var action: String? {
        switch prompt {
        case .renameBuddy, .renameGroup: "Rename"
        case .newGroup: "Add"
        case .delete(_, let permanently): permanently ? "Delete Permanently" : "Move to Trash"
        case .summaryDelete: "Move to Trash"
        case .problem: nil
        }
    }

    private var destructive: Bool {
        switch prompt {
        case .delete, .summaryDelete: true
        default: false
        }
    }

    private func confirm() {
        let state = AppState.shared
        switch prompt {
        case .renameBuddy(let b):
            guard ScreenNames.rename(b.id, to: name) else {
                problem = "Screen names are 3 to 16 letters, numbers or underscores, starting with a letter."
                return
            }
        case .renameGroup(let g): state.renameGroup(g, to: name)
        case .newGroup(let b):
            if let b { state.move(b.id, to: name) } else { state.addGroup(name) }
        case .delete(let b, let permanently):
            if let p = state.delete(b, permanently: permanently) {
                problem = p
                return
            }
        case .summaryDelete(let b): BuddyListUI.summaryDelete(b)
        case .problem: break
        }
        dismiss()
    }
}
