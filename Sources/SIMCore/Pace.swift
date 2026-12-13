import Foundation

/// How fast busy motion (drifting wallpaper, marquee names) runs: quick while the
/// agent streams output, slowing the longer it goes quiet.
public enum Pace {
    public static let normal = 1.0

    /// A few fixed steps, so views and phones only hear about real changes.
    public static func level(silence: TimeInterval) -> Double {
        switch silence {
        case ..<2: 1.6
        case ..<6: 1.0
        case ..<15: 0.6
        default: 0.35
        }
    }
}
