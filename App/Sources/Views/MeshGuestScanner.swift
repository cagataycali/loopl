#if LOOPL_MESH
import AVFoundation
import SwiftUI
import VisionKit

/// Check a Mesh profile in person. The camera never feeds the model or the radio.
/// Only the first QR string reaches the pending invitation, never an opened link.
struct MeshGuestScanner: View {
    static var supported: Bool { DataScannerViewController.isSupported }
    let result: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var ready = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ViewThatFits(in: .vertical) {
                    Text("Point at the QR code in the guest’s Mesh profile. This only checks the ID on your device.")
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Scan the guest’s Mesh ID.")
                }
                .font(.callout).multilineTextAlignment(.center)
                if ready {
                    Scanner(result: result)
                        .frame(minHeight: 140)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding()
            .navigationTitle("Scan guest code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task {
                let authorized = await AVCaptureDevice.requestAccess(for: .video)
                guard !Task.isCancelled else { return }
                if authorized && DataScannerViewController.isAvailable { ready = true }
                else { result(nil) }
            }
        }
    }

    private struct Scanner: UIViewControllerRepresentable {
        let result: (String?) -> Void
        func makeCoordinator() -> Coordinator { Coordinator(result) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let view = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                 isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
            view.delegate = context.coordinator
            return view
        }

        func updateUIViewController(_ view: DataScannerViewController, context: Context) {
            guard !view.isScanning, !context.coordinator.finished else { return }
            do { try view.startScanning() }
            catch {
                let coordinator = context.coordinator
                Task { @MainActor in coordinator.finish(view, code: nil) }
            }
        }

        static func dismantleUIViewController(_ view: DataScannerViewController, coordinator: Coordinator) {
            coordinator.finished = true
            view.delegate = nil
            view.stopScanning()
        }

        @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            private let result: (String?) -> Void
            var finished = false
            init(_ result: @escaping (String?) -> Void) { self.result = result }

            func finish(_ scanner: DataScannerViewController, code: String?) {
                guard !finished else { return }
                finished = true
                scanner.stopScanning()
                result(code)
            }

            func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem],
                             allItems: [RecognizedItem]) {
                for case .barcode(let barcode) in items {
                    if let code = barcode.payloadStringValue {
                        finish(scanner, code: code)
                        return
                    }
                }
            }

            func dataScanner(_ scanner: DataScannerViewController,
                             becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
                finish(scanner, code: nil)
            }
        }
    }
}
#endif
