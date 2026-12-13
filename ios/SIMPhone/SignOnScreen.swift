import SwiftUI

/// Sign On: pair with a Mac once, then sign on to reach its chats.
struct SignOnScreen: View {
    private var link = PhoneLink.shared
    @State private var pasteFailed = false
    @State private var scanning = false
    @State private var confirmUnpair = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 6) {
                Art.image("critter-clear")?.resizable().interpolation(.high).scaledToFit().frame(width: 120)
                Text("SIM").font(.system(size: 44, weight: .heavy, design: .rounded)).foregroundStyle(Art.coral)
                Text("Slop Instant Messenger").font(.subheadline).foregroundStyle(.secondary)
            }
            // Same height either way, so the logo never moves.
            ZStack {
                if link.connecting {
                    ProgressView().controlSize(.large)
                } else if let p = link.problem {
                    Text(p).font(.callout).foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
            }
            .frame(height: 80)
            Spacer()
            if link.demo {
                signOn
            } else if let mac = link.macName {
                HStack(spacing: 56) {
                    ArtButton(art: "computer", title: "Unpair") { confirmUnpair = true }
                        .unpairDialog(from: mac, isPresented: $confirmUnpair, confirm: "Unpair")
                    signOn
                }
            } else {
                unpaired
            }
            Spacer().frame(height: 40)
        }
        .frame(maxWidth: .infinity)
        .background(Art.coral.opacity(0.12).ignoresSafeArea())
        .alert("That isn't a SIM pairing link", isPresented: $pasteFailed) {} message: {
            Text("Copy the link under the pairing code in SIM on your Mac, then try again.")
        }
        .fullScreenCover(isPresented: $scanning) {
            PairScanner { url in
                scanning = false
                _ = link.pair(with: url)
            }
        }
    }

    private var signOn: some View {
        ArtButton(art: "signon", title: "Sign On", action: link.signOn)
            .disabled(link.connecting)
    }

    private var unpaired: some View {
        VStack(spacing: 14) {
            ArtButton(art: "pair", title: "Pair") { scanning = true }
            Text("On your Mac, click Pair in the Buddy List, then scan the code.")
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 28)
            Button("Paste Pairing Link", action: paste).font(.footnote)
        }
    }

    private func paste() {
        guard let s = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: s), link.pair(with: url) else {
            pasteFailed = true
            return
        }
    }
}

extension View {
    /// Asks before forgetting the paired Mac.
    func unpairDialog(from mac: String, isPresented: Binding<Bool>, confirm: String) -> some View {
        confirmationDialog("Unpair from \(mac)?", isPresented: isPresented, titleVisibility: .visible) {
            Button(confirm, role: .destructive) { PhoneLink.shared.unpair() }
        } message: {
            Text("To use SIM again, scan the pairing code on your Mac.")
        }
    }
}

/// One of the app's mascot pictures over a label, as a big tap target.
struct ArtButton: View {
    let art: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Art.image(art)?.resizable().interpolation(.high).scaledToFit().frame(width: 64, height: 64)
                Text(title).font(.headline)
            }
            .foregroundStyle(.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview { SignOnScreen() }
