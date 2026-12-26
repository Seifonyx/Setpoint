import SwiftUI
import VisionKit

/// Apple's live scanner (the one the Camera app uses): point at a barcode and it's read straight away. Or choose a photo
/// of one, or type its number.
struct BarcodeScreen: View {
    @Environment(\.dismiss) private var dismiss
    let found: (String) -> Void
    @State private var typed = ""
    @State private var typing = false
    @State private var choosing = false
    @State private var reading = false   // the chosen photo
    @State private var none = false      // no barcode in it

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    Scanner(paused: choosing || reading || none || typing) { code in found(code) }.ignoresSafeArea()
                } else {
                    ContentUnavailableView("Camera not available", systemImage: "camera", description: Text("Allow camera access in Settings, choose a photo, or type the number."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .brandList()
            .overlay(alignment: .bottom) { ChooseButton { choosing = true }.padding(.bottom, 16).disabled(reading) }
            .overlay { if reading { WaitNote("Looking for the barcode…") } }
            .choosesPhoto($choosing) { read($0) }
            .navigationTitle("Scan barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Type the number", systemImage: "keyboard") { typing = true } }
            }
            .alert("Barcode number", isPresented: $typing) {
                TextField("Barcode", text: $typed).keyboardType(.numberPad)
                Button("Look up") { let d = typed.filter(\.isNumber); if d.count >= 8 { found(d) } }
                Button("Cancel", role: .cancel) {}
            }
            .alert("No barcode in this photo", isPresented: $none) {
                Button("Choose another photo") { choosing = true }
                Button("Type the number") { typing = true }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Try one that's closer and sharp, with the whole barcode in it.") }
        }
    }

    private func read(_ photo: UIImage) {
        reading = true
        Task {
            let code = await LabelOCR.barcode(photo)
            reading = false
            if let code { UINotificationFeedbackGenerator().notificationOccurred(.success); found(code) } else { none = true }
        }
    }
}

private struct Scanner: UIViewControllerRepresentable {
    /// While you choose a photo or type: it doesn't read what the phone happens to point at.
    let paused: Bool
    let found: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])], qualityLevel: .balanced,
                                           isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if paused, vc.isScanning { vc.stopScanning() } else if !paused, !vc.isScanning, !context.coordinator.done { try? vc.startScanning() }
    }
    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        private(set) var done = false
        init(found: @escaping (String) -> Void) { self.found = found }
        func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in items {
                if case .barcode(let b) = item, let v = b.payloadStringValue, v.count >= 8 {
                    done = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    s.stopScanning()
                    found(v)
                    return
                }
            }
        }
    }
}
