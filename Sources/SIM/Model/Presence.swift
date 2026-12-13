import AppKit
import Observation
import Foundation

struct WeakWindow { weak var window: NSWindow? }

/// One buddy's live status, observed per row. Updated only by `AppState`.
@MainActor
@Observable
final class Presence {
    var inSIM = false
    /// Running in a terminal or another app, not in SIM.
    var elsewhere = false
    var busy = false
    var pace = Pace.normal
    var isOn: Bool { inSIM || elsewhere }
}
