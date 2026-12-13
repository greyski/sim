import SwiftUI

/// Text with a band of `color` sweeping across it letter by letter while `active`.
/// Holds still when motion is off or Reduce Motion is on.
public struct MarqueeText: View {
    let text: String
    let color: Color
    var active: Bool
    /// Scales the sweep speed; see `Pace`.
    var pace: Double
    @Environment(\.wallpaperMotion) private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let step = 0.09
    private static let band = 3

    public init(text: String, color: Color, active: Bool = true, pace: Double = Pace.normal) {
        self.text = text
        self.color = color
        self.active = active
        self.pace = pace
    }

    private var step: Double { Self.step / max(pace, 0.1) }

    public var body: some View {
        if active && motion && !reduceMotion {
            TimelineView(.periodic(from: .now, by: step)) { ctx in
                lit(at: ctx.date)
            }
        } else {
            Text(text)
        }
    }

    /// The letters, with the band at its spot for `date`; a short pause between passes.
    private func lit(at date: Date) -> Text {
        let letters = Array(text)
        let cycle = letters.count + Self.band * 2
        let head = Int(date.timeIntervalSinceReferenceDate / step) % max(cycle, 1)
        return letters.indices.reduce(Text("")) { out, i in
            let on = i <= head && i > head - Self.band
            return out + Text(String(letters[i])).foregroundColor(on ? color : nil)
        }
    }
}
