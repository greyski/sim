import CoreImage.CIFilterBuiltins
import SwiftUI

/// Shows the pairing QR code for the phone app, and whether a phone is connected.
struct PairPhoneView: View {
    private var bridge = PhoneBridge.shared
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var pairing: Pairing?
    @State private var confirmForget = false
    @State private var relayText = ""
    @State private var badRelay = false

    var body: some View {
        VStack(spacing: 0) {
            Banner(title: "Pair iPhone", subtitle: "Your chats, on your phone")
            VStack(spacing: 14) {
                if let pairing, let qr = PairPhoneView.qr(pairing.url.absoluteString) {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 200, height: 200)
                        .padding(10)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                }
                Text("Open the Camera on your iPhone and point it at this code, then tap the link to open SIM. It connects directly on the same Wi-Fi, and through the relay when you're away.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Circle().fill(bridge.connected > 0 ? Color.green : Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
                    Text(bridge.connected == 0 ? "No phone connected"
                         : bridge.connected == 1 ? "1 phone connected" : "\(bridge.connected) phones connected")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let p = bridge.problem {
                    Text(p).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Relay").font(.caption).foregroundStyle(.secondary)
                    TextField("Default relay", text: $relayText)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout)
                        .onSubmit(applyRelay)
                    if badRelay {
                        Text("Use a ws:// or wss:// address.").font(.caption).foregroundStyle(.red)
                    }
                }
                .help("Where your phone reaches this Mac when it's away. Leave empty for the default.")
                Button("Forget Paired Phones…") { confirmForget = true }
                    .help("Makes a new code. Phones paired before will need to scan again.")
            }
            .padding(18)
            .frame(maxHeight: .infinity)
            .background(Theme.body)
        }
        .frame(width: 340, height: 540)
        .simWindow(.utility, filled: false)
        .onAppear {
            pairing = bridge.pairingForDisplay()
            relayText = bridge.relayText
        }
        .onChange(of: bridge.connected) { old, new in
            guard PairPhoneView.justPaired(from: old, to: new) else { return }
            Task {
                try? await Task.sleep(for: PairPhoneView.closeDelay)
                if bridge.connected > 0 { dismissWindow(id: "pair") }
            }
        }
        .confirmationDialog("Forget paired phones?", isPresented: $confirmForget) {
            Button("Forget", role: .destructive) {
                bridge.forgetPhones()
                pairing = bridge.pairingForDisplay()
            }
        } message: {
            Text("Phones paired before will disconnect and need to scan the new code.")
        }
    }

    private func applyRelay() {
        badRelay = !bridge.setRelay(relayText)
        if !badRelay { pairing = bridge.pairingForDisplay() }
    }

    /// The first phone connecting while the window is up means the code did its job.
    /// A window opened with a phone already connected stays open.
    static func justPaired(from old: Int, to new: Int) -> Bool { old == 0 && new > 0 }

    /// Long enough to see the status turn to connected before the window goes.
    static let closeDelay: Duration = .seconds(1.2)

    /// A crisp QR code, one pixel per module (scale it with `.interpolation(.none)`).
    static func qr(_ text: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage,
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return NSImage(cgImage: cg, size: out.extent.size)
    }
}
