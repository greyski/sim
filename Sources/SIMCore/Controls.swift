import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

/// A checkbox symbol, filled with `tint` when on.
public struct Checkbox: View {
    let on: Bool
    let tint: Color

    public init(on: Bool, tint: Color) {
        self.on = on
        self.tint = tint
    }

    public var body: some View {
        Image(systemName: on ? "checkmark.square.fill" : "square")
            .foregroundStyle(on ? tint : .secondary)
    }
}

extension View {
    /// The pointing-hand cursor on hover while enabled, where there is a cursor to change
    /// (macOS 14 has no `pointerStyle`). Apply it before `.disabled` so it sees the control's state.
    public func handCursor() -> some View { modifier(HandCursor()) }

    /// The soft highlight behind the chosen item in a row or grid of choices.
    public func pickedHighlight(_ on: Bool) -> some View {
        background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor.opacity(0.25) : .clear))
    }
}

private struct HandCursor: ViewModifier {
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        #if canImport(AppKit)
        content.onContinuousHover { phase in
            if case .active = phase, enabled { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        #else
        content
        #endif
    }
}
