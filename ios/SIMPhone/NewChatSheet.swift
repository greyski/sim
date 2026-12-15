import SIMCore
import SwiftUI

/// New IM: pick a group and type the first message. Send asks the Mac to start the
/// chat and waits for its id, then hands it to `opened` and closes.
struct NewChatSheet: View {
    let opened: (String) -> Void
    private var link = PhoneLink.shared
    @Environment(\.dismiss) private var dismiss
    @State private var group = ""
    @State private var text = ""
    @State private var request: String?
    @State private var problem: String?
    @FocusState private var focused: Bool

    init(opened: @escaping (String) -> Void) { self.opened = opened }

    var body: some View {
        let groups = link.groupNames
        let starting = request != nil
        NavigationStack {
            Form {
                Section {
                    TextField("Message", text: $text, axis: .vertical)
                        .lineLimit(4...12)
                        .focused($focused)
                        .disabled(starting)
                } footer: {
                    Text("Your Mac starts a new buddy with this message.")
                }
                if groups.count > 1 {
                    Picker("Group", selection: $group) {
                        ForEach(groups, id: \.self) { Text($0).tag($0) }
                    }
                    .disabled(starting)
                }
                if starting {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Starting…").foregroundStyle(.secondary)
                    }
                } else if let problem {
                    Text(problem).foregroundStyle(.red)
                }
            }
            .navigationTitle("New IM")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(starting ? "Close" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send", action: send)
                        .disabled(starting || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .tint(link.profile.tint.color)
        .onAppear {
            if group.isEmpty { group = groups.first ?? "" }
            focused = true
        }
        .onChange(of: request.flatMap { link.started[$0] }) { _, chat in
            guard let chat else { return }
            opened(chat)
            dismiss()
        }
    }

    private func send() {
        problem = nil
        guard let r = link.newChat(text, group: group.isEmpty ? nil : group) else {
            problem = "Not connected. Try again once your Mac is back."
            return
        }
        request = r
        focused = false
    }
}
