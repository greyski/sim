import SwiftUI

@main
struct SIMPhoneApp: App {
    private var link = PhoneLink.shared
    @Environment(\.scenePhase) private var phase

    init() {
        // With `-demo YES`, `-signedOn YES` or `-open <chat>` skip Sign On (for screenshots).
        let d = UserDefaults.standard
        if d.bool(forKey: "demo"), d.bool(forKey: "signedOn") || d.string(forKey: "open") != nil {
            PhoneLink.shared.signOn()
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if link.signedOn {
                    BuddyListScreen()
                        .transition(.move(edge: .trailing))
                } else {
                    SignOnScreen()
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: link.signedOn)
            .tint(Art.coral)
            .onOpenURL { _ = link.pair(with: $0) }
            .onChange(of: phase) { if phase == .active { link.resume() } }
        }
    }
}
