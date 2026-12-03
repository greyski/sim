import AppKit
import Observation
import Foundation

/// A non-owning reference to an IM window.
struct WeakWindow { weak var window: NSWindow? }

/// One buddy's live status, observed per row so a Buddy List row redraws
/// only when its own buddy changes. Owned and updated by `AppState`; views
/// only read it.
@MainActor
@Observable
final class Presence {
    var inSIM = false
    /// Running in a terminal or another app (and not open in SIM).
    var elsewhere = false
    var busy = false
    var isOn: Bool { inSIM || elsewhere }
}
