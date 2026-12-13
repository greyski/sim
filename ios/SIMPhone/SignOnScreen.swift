import SwiftUI

/// Sign On: pair with a Mac once, then sign on to reach its chats.
struct SignOnScreen: View {
    private var link = PhoneLink.shared
    @State private var pasteFailed = false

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
            Text("Copy the link under the QR code in SIM on your Mac (Setup ▸ Pair iPhone…), then try again.")
        }
    }

    private func paired(_ mac: String) -> some View {
        VStack(spacing: 8) {
            Label(mac, systemImage: "desktopcomputer").font(.headline)
            Text("Chats come from SIM on this Mac.").font(.caption).foregroundStyle(.secondary)
            Button("Pair a different Mac", action: paste).font(.caption)
        }
    }

    private var unpaired: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pair with your Mac").font(.headline)
            Text("On your Mac, open SIM and choose **Pair iPhone…** from the Setup menu. Then point your iPhone's Camera at the code and tap the link.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Paste Pairing Link", action: paste).font(.callout)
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
