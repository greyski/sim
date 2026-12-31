import SwiftUI

/// A question from the agent: one button per option, or checkboxes plus Send.
/// Stays usable while the agent works; the answer goes out like any message sent mid-reply.
public struct ChoiceCard: View {
    let choices: Choices
    let answered: Bool
    let accent: Color
    let ink: Color
    let fill: Color
    let minOptionHeight: CGFloat
    let tapped: () -> Void
    let answer: (String) -> Void
    @State private var picks: Set<String>

    /// `answer` gets the picked option, or the ticked ones joined. `tapped` runs on every
    /// press, for feedback. `picks` pre-ticks options; tests use it to draw a ticked card.
    public init(choices: Choices, answered: Bool, accent: Color, ink: Color = Design.ink,
                fill: Color = Design.band, minOptionHeight: CGFloat = 0, picks: Set<String> = [],
                tapped: @escaping () -> Void = {}, answer: @escaping (String) -> Void) {
        self.choices = choices
        self.answered = answered
        self.accent = accent
        self.ink = ink
        self.fill = fill
        self.minOptionHeight = minOptionHeight
        self.tapped = tapped
        self.answer = answer
        _picks = State(initialValue: picks)
    }

    public var body: some View {
        let enabled = !answered
        VStack(alignment: .leading, spacing: 6) {
            if !choices.question.isEmpty {
                Text(choices.question).font(.body.weight(.semibold))
            }
            ForEach(choices.options, id: \.self) { option in
                if choices.multiple {
                    let on = picks.contains(option)
                    row(option, checked: on, enabled: enabled) {
                        if on { picks.remove(option) } else { picks.insert(option) }
                    }
                } else {
                    row(option, checked: nil, enabled: enabled) { answer(Choices.answer(option)) }
                }
            }
            if choices.multiple && !answered {
                HStack {
                    Text("Pick any, or type your own answer.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Send") {
                        tapped()
                        answer(choices.answer(picks: picks))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .disabled(picks.isEmpty)
                }
            } else if !answered {
                Text("Or type your own answer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: 420, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(fill.opacity(0.6)))
    }

    private func row(_ title: String, checked: Bool?, enabled: Bool, action: @escaping () -> Void) -> some View {
        ChoiceOption(title: title, checked: checked, enabled: enabled, accent: accent, ink: ink,
                     minHeight: minOptionHeight) {
            tapped()
            action()
        }
    }
}

/// One answer row in a `ChoiceCard`. `checked` is nil for single choice.
public struct ChoiceOption: View {
    let title: String
    let checked: Bool?
    let enabled: Bool
    let accent: Color
    let ink: Color
    let minHeight: CGFloat
    let action: () -> Void
    @State private var hovering: Bool

    /// `minHeight` keeps rows big enough to touch. `hovering` starts the row
    /// highlighted; tests use it to draw the hover look.
    public init(title: String, checked: Bool?, enabled: Bool, accent: Color, ink: Color = Design.ink,
                minHeight: CGFloat = 0, hovering: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.checked = checked
        self.enabled = enabled
        self.accent = accent
        self.ink = ink
        self.minHeight = minHeight
        self.action = action
        _hovering = State(initialValue: hovering)
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let checked {
                    Checkbox(on: checked, tint: accent)
                }
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(OptionStyle(hovering: hovering && enabled, checked: checked == true, accent: accent, ink: ink,
                                 minHeight: minHeight))
        .handCursor()
        .disabled(!enabled)
        .onContinuousHover { phase in
            if case .active = phase { hovering = true } else { hovering = false }
        }
        .accessibilityAddTraits(checked == true ? .isSelected : [])
    }
}

/// The fill behind a `ChoiceOption`: darker on hover and press, tinted when ticked.
private struct OptionStyle: ButtonStyle {
    let hovering: Bool
    let checked: Bool
    let accent: Color
    let ink: Color
    let minHeight: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = checked ? accent.opacity(configuration.isPressed ? 0.32 : hovering ? 0.26 : 0.18)
            : Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.11 : 0.06)
        configuration.label
            .foregroundStyle(ink.opacity(isEnabled ? 1 : 0.45))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: minHeight)
            .background(RoundedRectangle(cornerRadius: 8).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}
