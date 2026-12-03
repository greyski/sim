import AppKit
import SwiftUI

/// The Classic Mode formatting toolbar, in the classic style: text color,
/// background color, smaller / normal / larger, bold, italic, underline, link,
/// and smileys.
///
/// Buttons forward to a `FormatController`; bold, italic, and underline show
/// as pressed from its published state. Color and smiley pickers are popovers
/// anchored to their own buttons, with at most one open at a time.
struct FormatBar: View {
    let fmt: FormatController
    let enabled: Bool
    @State private var picking: Picker?

    enum Picker: Identifiable { case text, back, smiley; var id: Self { self } }

    var body: some View {
        HStack(spacing: 2) {
            tool("Text Color", popover: .text) {
                Text("A").font(.custom("Times New Roman", size: 16).bold()).foregroundStyle(Classic.buddyBlue)
            }
            tool("Background Color", popover: .back) {
                Text("A").font(.custom("Times New Roman", size: 13).bold()).foregroundStyle(.white)
                    .frame(width: 16, height: 16).background(Classic.buddyBlue)
            }
            divider
            tool("Smaller Text", action: { fmt.size(step: -1) }) {
                HStack(spacing: 0) {
                    Text("A").font(.system(size: 9, weight: .heavy))
                    Text("▼").font(.system(size: 6))
                }
            }
            tool("Normal Text", action: { fmt.size(step: nil) }) {
                Text("A").font(.system(size: 12, weight: .heavy))
            }
            tool("Larger Text", action: { fmt.size(step: 1) }) {
                HStack(spacing: 0) {
                    Text("▲").font(.system(size: 6))
                    Text("A").font(.system(size: 15, weight: .heavy))
                }
            }
            divider
            tool("Bold", on: fmt.bold, action: fmt.toggleBold) {
                Text("B").font(.custom("Times New Roman", size: 16).bold())
            }
            tool("Italic", on: fmt.italic, action: fmt.toggleItalic) {
                Text("I").font(.custom("Times New Roman", size: 16).italic())
            }
            tool("Underline", on: fmt.underline, action: fmt.toggleUnderline) {
                Text("U").font(.custom("Times New Roman", size: 16)).underline()
            }
            divider
            tool("Insert Link", action: fmt.link) {
                Text("link").font(.system(size: 12, weight: .bold)).underline().foregroundStyle(Classic.buddyBlue)
            }
            tool("Smileys", popover: .smiley) {
                Text("🙂").font(.system(size: 14))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Classic.blue)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    @ViewBuilder private func pickerContent(_ p: Picker) -> some View {
        switch p {
        case .text: palette { fmt.textColor($0) }
        case .back: palette { fmt.backColor($0) }
        case .smiley: smileys
        }
    }

    private var divider: some View {
        Rectangle().fill(Classic.boxBorder).frame(width: 1, height: 18).padding(.horizontal, 4)
    }

    private func tool<L: View>(_ help: String, on: Bool = false, popover: Picker? = nil,
                               action: @escaping () -> Void = {}, @ViewBuilder label: () -> L) -> some View {
        Button { if let popover { picking = popover } else { action() } } label: {
            label()
                .frame(width: 24, height: 22)
                .background(on ? Classic.white : Color.clear)
                .overlay(Rectangle().strokeBorder(on ? Classic.boxBorder : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .popover(isPresented: Binding(get: { popover != nil && picking == popover },
                                      set: { if !$0, picking == popover { picking = nil } }),
                 arrowEdge: .top) {
            if let popover { pickerContent(popover) }
        }
    }

    /// The classic 16 colors plus a row of softer ones, and "Default".
    private static let colors: [UInt32] = [
        0x000000, 0x808080, 0x800000, 0x808000, 0x008000, 0x008080, 0x000080, 0x800080,
        0xFFFFFF, 0xC0C0C0, 0xFF0000, 0xFFFF00, 0x00FF00, 0x00FFFF, 0x0000FF, 0xFF00FF,
        0xFF8040, 0xFFCC99, 0x99CC00, 0x66CCFF, 0x3366FF, 0x9966CC, 0xFF6699, 0x996633,
    ]

    private func palette(_ pick: @escaping (NSColor?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(18), spacing: 3), count: 8), spacing: 3) {
                ForEach(Self.colors, id: \.self) { c in
                    Button { pick(NSColor(Color(hex: c))); picking = nil } label: {
                        Rectangle().fill(Color(hex: c)).frame(width: 18, height: 18)
                            .overlay(Rectangle().strokeBorder(Color.black.opacity(0.4)))
                    }
                    .buttonStyle(.plain)
                }
            }
            Button("Default") { pick(nil); picking = nil }
                .buttonStyle(.bordered)
        }
        .padding(10)
    }

    /// Classic smileys as emoji, with their classic names as tooltips.
    private static let faces: [(String, String)] = [
        ("🙂", "Smile"), ("😉", "Wink"), ("😛", "Sticking Out Tongue"), ("😮", "Surprised"),
        ("🙁", "Frown"), ("😢", "Crying"), ("😎", "Cool"), ("😆", "Laughing"),
        ("😘", "Kiss"), ("😳", "Embarrassed"), ("😇", "Innocent"), ("🤐", "Lips Are Sealed"),
        ("😐", "Undecided"), ("😠", "Yelling"), ("🤑", "Money Mouth"), ("🤪", "Wacky"),
    ]

    private var smileys: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 4), count: 4), spacing: 4) {
            ForEach(Self.faces, id: \.0) { face, name in
                Button { fmt.insert(face); picking = nil } label: {
                    Text(face).font(.system(size: 18)).frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help(name)
            }
        }
        .padding(10)
    }
}
