import SIMCore
import SwiftUI

@main
struct SIMPhoneApp: App {
    @UIApplicationDelegateAdaptor private var push: Push
    private var link = PhoneLink.shared
    @Environment(\.scenePhase) private var phase
    /// A pairing link opened from outside the app, waiting for a yes.
    @State private var incoming: Pairing?

    init() {
        let d = UserDefaults.standard
        Events.record("app.launch")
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
            .overlay(alignment: .top) { NoticeBanner() }
            .tint(Art.coral)
            // A link can come from anywhere, so it never re-pairs without asking.
            .onOpenURL { incoming = Pairing(url: $0) }
            .confirmationDialog(incoming.map { "Pair with \($0.service)?" } ?? "",
                                isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }),
                                titleVisibility: .visible, presenting: incoming) { p in
                Button("Pair") { link.pair(p) }
            } message: { p in
                Text(p.relay.map { "Away from home it connects through \($0.host ?? $0.absoluteString)." }
                     ?? "Only pair with a Mac you own.")
            }
            .onChange(of: phase) { if phase == .active { link.resume() } }
            #if DEBUG
            // Debug builds keep the screen on while signed on, for testing the connection.
            .onChange(of: link.signedOn, initial: true) { UIApplication.shared.isIdleTimerDisabled = link.signedOn }
            #endif
        }
    }
}
