import AVFoundation
import SIMCore
import SwiftUI
import VisionKit

/// Full-screen camera that looks for the pairing code SIM shows on the Mac,
/// or takes a pairing link from the clipboard. Calls `found` with the first
/// valid pairing link; other codes are ignored.
struct PairScanner: View {
    let found: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var pasteFailed = false

    var body: some View {
        NavigationStack {
            content
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Scan Pairing Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Paste Link", action: paste)
                    }
                }
                .alert("That isn't a SIM pairing link", isPresented: $pasteFailed) {} message: {
                    Text("Copy the link under the pairing code in SIM on your Mac, then try again.")
                }
        }
        .task {
            if access == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                access = AVCaptureDevice.authorizationStatus(for: .video)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch access {
        case .notDetermined:
            Color.black
        case .authorized where DataScannerViewController.isSupported:
            QRScanner(found: found)
                .ignoresSafeArea()
                .overlay(alignment: .bottom) {
                    Text("On your Mac, click Pair in the Buddy List, then point your camera at the code.")
                        .font(.callout.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 48)
                }
        case .authorized:
            unavailable("This device can't scan codes.", detail: "Copy the pairing link from SIM on your Mac, then tap Paste Link.")
        default:
            unavailable("SIM needs the camera to scan the code.", detail: "Turn on Camera for SIM in Settings.") {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        }
    }

    private func paste() {
        guard let s = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: s), Pairing(url: url) != nil else {
            pasteFailed = true
            return
        }
        found(url)
    }

    private func unavailable(_ title: String, detail: String,
                             @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "camera")
        } description: {
            Text(detail)
        } actions: {
            action()
        }
    }
}

/// VisionKit's live scanner, set up for QR codes only.
private struct QRScanner: UIViewControllerRepresentable {
    let found: (URL) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                           qualityLevel: .balanced, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        guard !vc.isScanning, DataScannerViewController.isAvailable else { return }
        try? vc.startScanning()
    }

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (URL) -> Void
        private var done = false

        init(found: @escaping (URL) -> Void) { self.found = found }

        func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            check(added, scanner)
        }

        func dataScanner(_ scanner: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) {
            check(updated, scanner)
        }

        private func check(_ items: [RecognizedItem], _ scanner: DataScannerViewController) {
            guard !done else { return }
            for case .barcode(let code) in items {
                guard let s = code.payloadStringValue, let url = URL(string: s), Pairing(url: url) != nil else { continue }
                done = true
                scanner.stopScanning()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                found(url)
                return
            }
        }
    }
}
