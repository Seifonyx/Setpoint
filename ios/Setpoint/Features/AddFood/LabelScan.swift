import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// The camera, for one photo (a nutrition label, your plate). With no camera (or none allowed) it's your photos instead.
struct PhotoCamera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    /// The camera was turned off for Setpoint: iOS would show a black screen.
    static var blocked: Bool { [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) && !Self.blocked ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

struct PhotoBox: Identifiable {
    let id = UUID(); let image: UIImage
    /// The UI tests have no camera: they open the page with a photo of their own (-labelphoto /path/to/photo.jpg).
    static func test(_ key: String) -> PhotoBox? {
        guard ProcessInfo.processInfo.arguments.contains("-uitest"), let f = UserDefaults.standard.string(forKey: key), let i = UIImage(contentsOfFile: f) else { return nil }
        return PhotoBox(image: i)
    }
}

/// A photographed nutrition label: read on this iPhone, then a new food filled in from it for you to check. If it can't
/// be read it says so, with another try one tap away.
struct LabelSheet: View {
    @State var photo: UIImage
    var name = ""
    /// The barcode that wasn't found: kept with the food, so scanning it next time finds yours.
    var code: String?
    let saved: (String) -> Void
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var read: LabelRead?
    @State private var cut: UIImage?
    @State private var turn = 0          // each photo tried
    @State private var reading = true
    @State private var byHand = false
    @State private var camera = false
    @State private var choosing = false
    @State private var chosen: PhotosPickerItem?

    var body: some View {
        Group {
            if byHand || (read != nil && !reading) {
                CustomFoodSheet(food: nil, prefill: name, label: byHand ? nil : read, photo: cut ?? photo, code: code, saved: saved)
            } else {
                waiting
            }
        }
        .task(id: turn) { await work() }
        .sensoryFeedback(.success, trigger: read) { _, new in new != nil }
    }

    private var waiting: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(uiImage: photo).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: Radius.card))
                    .frame(maxHeight: reading ? .infinity : 260)
                    .overlay(alignment: .bottom) {
                        if reading {
                            HStack(spacing: 10) { ProgressView(); Text("Reading the label…").font(.brand(.subheadline, .semibold)) }
                                .padding(.horizontal, 16).padding(.vertical, 10).glassEffect(.regular, in: .capsule).padding(14)
                                .accessibilityElement(children: .combine)
                        }
                    }
                    .accessibilityHidden(!reading)
                if !reading {
                    VStack(spacing: 6) {
                        Text("Couldn't read this label").font(.brand(.title3, .semibold))
                        Text("Fill the photo with the nutrition table, held flat and in good light.")
                            .font(.brand(.subheadline)).foregroundStyle(Brand.ink2).multilineTextAlignment(.center)
                    }
                    VStack(spacing: 10) {
                        Button { camera = true } label: { Label("Take another photo", systemImage: "camera").frame(maxWidth: .infinity, minHeight: 40) }
                            .buttonStyle(.glassProminent).tint(Brand.green)
                        Button { choosing = true } label: { Label("Choose a photo", systemImage: "photo").frame(maxWidth: .infinity, minHeight: 40) }
                            .buttonStyle(.glass)
                        Button { byHand = true } label: { Label("Type it in", systemImage: "keyboard").frame(maxWidth: .infinity, minHeight: 40) }
                            .buttonStyle(.glass)
                    }
                    .font(.brand(.body, .semibold))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .paperPage()
            .navigationTitle("Nutrition label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } } }
        }
        .fullScreenCover(isPresented: $camera) {
            PhotoCamera { i in camera = false; if let i { again(i) } }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $choosing, selection: $chosen, matching: .images)
        .onChange(of: chosen) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let i = UIImage(data: d) { again(i) }
                chosen = nil
            }
        }
    }

    private func again(_ i: UIImage) { photo = i; cut = nil; read = nil; reading = true; turn += 1 }

    private func work() async {
        guard reading else { return }
        let engine = store.engineRef
        let (r, c) = await LabelOCR.read(photo) { await engine.readLabel($0) }
        guard !Task.isCancelled else { return }
        // (no animation: this page and the form each have a title bar, and iOS got stuck fading one into the other)
        cut = c
        read = (r?.found ?? 0) >= 2 ? r : nil // one lone number isn't a label
        reading = false
    }
}
