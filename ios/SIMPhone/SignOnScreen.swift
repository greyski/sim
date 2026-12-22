import SIMCore
import SwiftUI

/// Sign On: pair with a Mac once, then sign on to reach its chats.
struct SignOnScreen: View {
    private var link = PhoneLink.shared
    @State private var scanning = false
    @State private var confirmUnpair = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 6) {
                Art.image("mascot-clear")?.resizable().interpolation(.high).scaledToFit().frame(width: 120)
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
            .animation(.smooth(duration: 0.25), value: link.connecting)
            .animation(.smooth(duration: 0.25), value: link.problem)
            Spacer()
            // Crossfades, so the buttons ease in and out as the pairing changes.
            ZStack {
                if link.demo {
                    signOn
                } else if let mac = link.macName {
                    HStack(spacing: 56) {
                        ArtButton(icon: "laptop", title: "Unpair") { confirmUnpair = true }
                            .unpairDialog(from: mac, isPresented: $confirmUnpair, confirm: "Unpair")
                        signOn
                    }
                    .transition(Self.swap)
                } else {
                    ArtButton(icon: "mobile_phone_with_arrow", title: "Pair") { scanning = true }
                        .transition(Self.swap)
                }
            }
            .animation(.smooth(duration: 0.35), value: link.macName)
            Spacer().frame(height: 40)
        }
        .frame(maxWidth: .infinity)
        .background(Art.coral.opacity(0.12).ignoresSafeArea())
        .fullScreenCover(isPresented: $scanning) {
            PairScanner { url in
                scanning = false
                _ = link.pair(with: url)
            }
        }
    }

    private static let swap = AnyTransition.opacity.combined(with: .scale(scale: 0.85))

    private var signOn: some View {
        ArtButton(icon: "key", title: "Sign On", action: link.signOn)
            .disabled(link.connecting)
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

/// A blobmoji over a label, as a big tap target.
struct ArtButton: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if let i = IconCatalog.image(icon) {
                    Image(platformImage: i).resizable().interpolation(.high).scaledToFit().frame(width: 40, height: 40).padding(10)
                }
                Text(title).font(.headline)
            }
            .foregroundStyle(.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview { SignOnScreen() }
