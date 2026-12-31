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
        // Paired phones always open on the Buddy List and connect right away.
        if d.string(forKey: "pair") == nil, PhoneLink.shared.paired {
            PhoneLink.shared.signOn()
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if link.paired {
                    BuddyListScreen()
                        .transition(.move(edge: .trailing))
                } else {
                    PairScreen()
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: link.paired)
            .overlay(alignment: .top) { NoticeBanner() }
            .tint(Design.brandText)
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
            .onChange(of: phase, initial: true) { old, new in
                link.setActive(new == .active)
                if new == .active, old != new { link.resume() }
            }
            #if DEBUG
            // Debug builds keep the screen on while signed on, for testing the connection.
            .onChange(of: link.signedOn, initial: true) { UIApplication.shared.isIdleTimerDisabled = link.signedOn }
            #endif
        }
    }
}
