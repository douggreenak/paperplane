#if os(iOS)
    import SwiftUI
    import Vision
    import VisionKit

    /// Live camera barcode scanning.
    struct BoardingPassScanner: UIViewControllerRepresentable {
        let found: (String) -> Void

        static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

        /// False only when the device has no suitable camera. Permission is asked when scanning starts.
        static var isSupported: Bool { DataScannerViewController.isSupported }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(
                recognizedDataTypes: [.barcode(symbologies: [.pdf417, .aztec, .qr, .dataMatrix])],
                isHighlightingEnabled: true)
            scanner.delegate = context.coordinator
            return scanner
        }

        func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
            if !scanner.isScanning { try? scanner.startScanning() }
        }

        static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
            scanner.stopScanning()
        }

        func makeCoordinator() -> Coordinator { Coordinator(found: found) }

        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            let found: (String) -> Void
            init(found: @escaping (String) -> Void) { self.found = found }

            func dataScanner(
                _ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]
            ) {
                for item in items {
                    if case .barcode(let code) = item, let text = code.payloadStringValue { found(text) }
                }
            }
        }
    }
#endif
