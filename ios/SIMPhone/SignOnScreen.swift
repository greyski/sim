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
            Spacer()
            Group {
                if let mac = link.macName, !link.demo { paired(mac) } else if !link.demo { unpaired } else { EmptyView() }
            }
            .padding(.horizontal, 28)

            if let p = link.problem {
                Text(p).font(.callout).foregroundStyle(.red)
                    .multilineTextAlignment(.center).padding(.horizontal, 28).padding(.top, 12)
            }

            if link.macName != nil || link.demo {
                Button { link.signOn() } label: {
                    VStack(spacing: 2) {
                        Art.image("signon")?.resizable().interpolation(.high).scaledToFit().frame(width: 64, height: 64)
                        Text("Sign On").font(.headline)
                    }
                    .foregroundStyle(.primary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(link.connecting)
                .overlay(alignment: .trailing) {
                    if link.connecting { ProgressView().offset(x: 36) }
                }
                .padding(.top, 24)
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

    private func paired(_ mac: String) -> some View {
        VStack(spacing: 8) {
            Label(mac, systemImage: "desktopcomputer").font(.headline)
            Text("Chats come from SIM on this Mac.").font(.caption).foregroundStyle(.secondary)
            Button("Unpair", role: .destructive) { confirmUnpair = true }
                .font(.caption)
                .confirmationDialog("Unpair from \(mac)?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                    Button("Unpair", role: .destructive) { link.unpair() }
                } message: {
                    Text("To use SIM again, scan the pairing code on your Mac.")
                }
        }
    }

    private var unpaired: some View {
        VStack(spacing: 14) {
            Button { scanning = true } label: {
                Label("Pair", systemImage: "qrcode.viewfinder")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            Text("On your Mac, click Pair in the Buddy List, then scan the code.")
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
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

#Preview { SignOnScreen() }
