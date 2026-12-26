import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// The camera, for one photo (a nutrition label, your plate): the shutter in the middle, your photos beside it, the
/// flash on the other side. A photo you take is shown first, to use or take again; one you choose goes straight on.
/// With no camera (or none allowed) it says so, and your photos are still there.
struct PhotoCamera: View {
    let title: LocalizedStringKey
    let done: (UIImage?) -> Void
    @State private var allowed: Bool?        // nil while iOS asks
    @State private var camera = Camera()
    @State private var taking = false
    @State private var taken: UIImage?
    @State private var choosing = false
    @State private var flash = UIImagePickerController.CameraFlashMode.auto
    /// The UI tests have no camera: a photo of their own stands in front of it (-camera /path/to/photo.jpg).
    private let scene = PhotoBox.test("camera")?.image

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { g in
                // the whole photo, 3 by 4: what you see is what it takes
                view.frame(width: g.size.width, height: g.size.width * 4 / 3).clipped()
                    .position(x: g.size.width / 2, y: g.size.height / 2)
            }
            .ignoresSafeArea()
            VStack(spacing: 0) {
                top
                Spacer(minLength: 0)
                bottom
            }
        }
        .environment(\.colorScheme, .dark) // over the camera's picture, whatever the app's own look
        .statusBarHidden()
        .choosesPhoto($choosing) { done($0) }
        .task { await ask() }
        .sensoryFeedback(.impact, trigger: taking) { _, new in new }
    }

    @ViewBuilder private var view: some View {
        if let taken { Image(uiImage: taken).resizable().scaledToFit().accessibilityLabel(Text("The photo you took")) }
        else if allowed == true {
            if let scene { Image(uiImage: scene).resizable().scaledToFill() }
            else { Viewfinder(camera: camera, flash: flash) { i in taking = false; taken = i } }
        } else if allowed == false {
            ContentUnavailableView {
                Label("Camera not available", systemImage: "camera")
            } description: {
                Text("Allow camera access in Settings, or choose a photo.")
            } actions: {
                if let settings = URL(string: UIApplication.openSettingsURLString) { Link("Open Settings", destination: settings).foregroundStyle(Brand.green) }
            }
        }
    }

    private var top: some View {
        ZStack {
            Text(title).font(.brand(.headline)).foregroundStyle(.white)
            HStack {
                Button { done(nil) } label: { Text("Cancel").font(.brand(.body)).padding(.horizontal, 16).frame(minHeight: 44) }
                    .buttonStyle(.plain).foregroundStyle(.white).glassEffect(.regular.interactive(), in: .capsule)
                Spacer()
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    @ViewBuilder private var bottom: some View {
        Group {
            if let taken {
                HStack(spacing: 12) {
                    Button { self.taken = nil } label: { Text("Retake").frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(.glass)
                    Button { done(taken) } label: { Text("Use photo").frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.glassProminent).tint(Brand.green)
                }
                .font(.brand(.body, .semibold))
            } else if allowed == false {
                ChooseButton { choosing = true }
            } else {
                HStack {
                    side("photo.on.rectangle", "Photos") { choosing = true }
                        .accessibilityLabel(Text("Choose a photo")).accessibilityIdentifier("camera-photos")
                    Spacer()
                    Button(action: take) {
                        Circle().fill(Brand.green).frame(width: 62, height: 62)
                            .padding(5).overlay(Circle().strokeBorder(.white, lineWidth: 4))
                            .scaleEffect(taking ? 0.92 : 1).animation(.snappy, value: taking)
                    }
                    .buttonStyle(.plain).disabled(allowed != true || taking)
                    .accessibilityLabel(Text("Take the photo")).accessibilityIdentifier("camera-shutter")
                    Spacer()
                    side(flash == .auto ? "bolt.badge.automatic" : flash == .on ? "bolt.fill" : "bolt.slash", flashWords) {
                        flash = flash == .auto ? .on : flash == .on ? .off : .auto
                    }
                    .accessibilityLabel(Text("Flash")).accessibilityValue(Text(flashWords))
                }
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 16)
    }
    private var flashWords: LocalizedStringKey { switch flash { case .on: "On"; case .off: "Off"; default: "Auto" } }
    private func side(_ icon: String, _ words: LocalizedStringKey, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).frame(width: 52, height: 52)
                    .glassEffect(.regular.interactive(), in: .circle)
                Text(words).font(.brand(.caption, .semibold)).lineLimit(1).fixedSize()
            }
            .frame(width: 64).foregroundStyle(.white).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func ask() async {
        guard allowed == nil else { return }
        if scene != nil { allowed = true; return }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { allowed = false; return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        default: allowed = false
        }
    }
    private func take() {
        if let scene { taken = scene; return }
        taking = true
        camera.picker?.takePicture()
        // pressed before the camera was ready, nothing comes back: the button works again
        Task { try? await Task.sleep(for: .seconds(4)); taking = false }
    }

    /// The camera on screen, for the shutter button.
    @MainActor final class Camera { weak var picker: UIImagePickerController? }

    /// What the camera sees: iOS's own camera with its buttons left out (they have no place for your photos).
    private struct Viewfinder: UIViewControllerRepresentable {
        let camera: Camera
        let flash: UIImagePickerController.CameraFlashMode
        let took: (UIImage?) -> Void
        func makeUIViewController(context: Context) -> UIImagePickerController {
            let p = UIImagePickerController()
            p.sourceType = .camera
            p.showsCameraControls = false
            p.cameraFlashMode = flash
            p.delegate = context.coordinator
            camera.picker = p
            return p
        }
        func updateUIViewController(_ p: UIImagePickerController, context: Context) { if p.cameraFlashMode != flash { p.cameraFlashMode = flash } }
        func makeCoordinator() -> Coordinator { Coordinator(took: took) }
        final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
            let took: (UIImage?) -> Void
            init(took: @escaping (UIImage?) -> Void) { self.took = took }
            func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
                took(info[.originalImage] as? UIImage)
            }
        }
    }
}

/// "Choose a photo" at the bottom of a camera page.
struct ChooseButton: View {
    let act: () -> Void
    var body: some View {
        Button(action: act) {
            Label("Choose a photo", systemImage: "photo.on.rectangle").font(.brand(.body, .semibold)).padding(.horizontal, 12).frame(minHeight: 44)
        }
        .buttonStyle(.glass)
        .accessibilityIdentifier("camera-photos")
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

extension View {
    /// Your photos, to choose one from. It's handed on once they've closed (a page opened while they're closing
    /// sometimes didn't).
    func choosesPhoto(_ open: Binding<Bool>, chosen: @escaping (UIImage) -> Void) -> some View { modifier(PhotoChooser(open: open, chosen: chosen)) }
}

private struct PhotoChooser: ViewModifier {
    @Binding var open: Bool
    let chosen: (UIImage) -> Void
    @State private var item: PhotosPickerItem?
    @State private var opening = false
    @State private var failed = false
    /// The UI tests' own photo, chosen for them (-choosephoto /path/to/photo.jpg).
    private let test = PhotoBox.test("choosephoto")?.image

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: Binding(get: { open && test == nil }, set: { open = $0 }), selection: $item, matching: .images)
            .onChange(of: open) { _, now in if now, let test { open = false; chosen(test) } }
            .onChange(of: item) { _, new in
                guard let new else { return }
                Task {
                    opening = true // one kept in iCloud takes a moment
                    let closed = Task { try? await Task.sleep(for: .milliseconds(500)) }
                    let image = (try? await new.loadTransferable(type: Data.self)).flatMap { UIImage(data: $0) }
                    await closed.value
                    item = nil; opening = false
                    if let image { chosen(image) } else { failed = true }
                }
            }
            .overlay { if opening { WaitNote("Opening the photo…") } }
            .alert("Couldn't open this photo", isPresented: $failed) { Button("OK", role: .cancel) {} } message: {
                Text("If it's kept in iCloud, check your connection.")
            }
    }
}

/// A small glass note over the page while something takes a moment.
struct WaitNote: View {
    let words: LocalizedStringKey
    init(_ words: LocalizedStringKey) { self.words = words }
    var body: some View {
        HStack(spacing: 10) { ProgressView(); Text(words).font(.brand(.subheadline, .semibold)) }
            .padding(.horizontal, 16).padding(.vertical, 12).glassEffect(.regular, in: .capsule)
            .accessibilityElement(children: .combine)
    }
}
