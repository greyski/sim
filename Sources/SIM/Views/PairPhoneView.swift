import CoreImage.CIFilterBuiltins
import SwiftUI

/// Shows the pairing QR code for the phone app, and whether a phone is connected.
struct PairPhoneView: View {
    private var bridge = PhoneBridge.shared
    @State private var pairing: Pairing?
    @State private var confirmForget = false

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
                Text("Open the Camera on your iPhone and point it at this code, then tap the link to open SIM. Both need to be on the same Wi-Fi.")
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
                Button("Forget Paired Phones…") { confirmForget = true }
                    .help("Makes a new code. Phones paired before will need to scan again.")
            }
            .padding(18)
            .frame(maxHeight: .infinity)
            .background(Theme.body)
        }
        .frame(width: 340, height: 470)
        .tint(Theme.select)
        .background(WindowChrome(kind: .signOn, classic: Classic.shared.on))
        .onAppear { pairing = bridge.pairingForDisplay() }
        .confirmationDialog("Forget paired phones?", isPresented: $confirmForget) {
            Button("Forget", role: .destructive) {
                bridge.forgetPhones()
                pairing = bridge.pairingForDisplay()
            }
        } message: {
            Text("Phones paired before will disconnect and need to scan the new code.")
        }
    }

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
