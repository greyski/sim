import SwiftUI

@main
struct SIMPhoneApp: App {
    private var link = PhoneLink.shared

    init() {
        // `-signedOn YES` or `-open <chat>` at launch skip Sign On (for screenshots).
        let d = UserDefaults.standard
        if d.bool(forKey: "signedOn") || d.string(forKey: "open") != nil { PhoneLink.shared.signOn(as: d.string(forKey: "screenName") ?? "Me") }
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
        }
    }
}
