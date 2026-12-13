import SwiftUI

@main
struct SIMPhoneApp: App {
    private var link = PhoneLink.shared
    @Environment(\.scenePhase) private var phase

    init() {
        let d = UserDefaults.standard
        #if DEBUG
        // `-pair <link>` pairs at launch, for testing in the simulator.
        if let s = d.string(forKey: "pair"), let url = URL(string: s) { _ = PhoneLink.shared.pair(with: url) }
        #endif
        // `-signedOn YES` or `-open <chat>` skip Sign On (for screenshots).
        if d.string(forKey: "pair") == nil, d.bool(forKey: "signedOn") || d.string(forKey: "open") != nil,
           d.bool(forKey: "demo") || PhoneLink.shared.pairing != nil {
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
