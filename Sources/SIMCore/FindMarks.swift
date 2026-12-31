import SwiftUI

extension TextSearch {
    /// `text` with every match of `query` given a `color` background.
    public static func marked(_ text: AttributedString, _ query: String?, color: Color) -> AttributedString {
        guard let query, !query.isEmpty else { return text }
        let plain = String(text.characters)
        var out = text
        for r in ranges(of: query, in: plain) {
            let lo = out.characters.index(out.characters.startIndex,
                                          offsetBy: plain.distance(from: plain.startIndex, to: r.lowerBound))
            let hi = out.characters.index(lo, offsetBy: plain.distance(from: r.lowerBound, to: r.upperBound))
            out[lo..<hi].backgroundColor = color
        }
        return out
    }
}

extension View {
    /// The soft highlight around the transcript line holding Find's selected match.
    public func findSelection(_ on: Bool) -> some View {
        background {
            if on { RoundedRectangle(cornerRadius: 6).fill(Color.yellow.opacity(0.18)).padding(-4) }
        }
    }
}

/// Find's "2 of 5", or "Not found".
public struct FindCount: View {
    let position: Int?
    let count: Int

    /// `position` is the selected match, from 0; nil when nothing matches.
    public init(position: Int?, count: Int) {
        self.position = position
        self.count = count
    }

    public var body: some View {
        Text(position.map { "\($0 + 1) of \(count)" } ?? "Not found")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}
