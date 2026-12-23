import SwiftUI
import PhotosUI

/// Progress photos, kept on this iPhone in photos.json in the web app's backup format
/// ({ bodyPhotos: [{ id, date, added, pose, full, thumb }] } with JPEG data URLs), so backups carry them both ways.
@MainActor
@Observable
final class PhotoLibrary {
    static let shared = PhotoLibrary()
    struct Photo: Identifiable, Hashable { let id: String; var date: String; let added: Double; var pose: String?; let full: String; let thumb: String; var u: Double? = nil; var syncUid: String? = nil }
    private(set) var photos: [Photo] = []
    private var other: [String: JSONValue] = [:]
    private var loading: Task<Void, Never>?
    private var writing: Task<Void, Never>?

    /// Reads the photos (once). The file is all of them as text, tens of MB, so it's read off the main thread: every
    /// open of the app needs it to sync them.
    func load() async {
        if let l = loading { return await l.value }
        let t = Task {
            let url = Store.photosURL
            let whole = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: url)).flatMap { JSONValue.parse($0)?.object } }.value
            if !Task.isCancelled, let whole { take(whole) }
        }
        loading = t
        await t.value
    }
    private func take(_ whole: [String: JSONValue]) {
        var o = whole
        let list = o.removeValue(forKey: "bodyPhotos")?.array ?? []
        other = o
        photos = list.compactMap { $0.object }.compactMap { p in
            guard let id = p["id"]?.string, let full = p["full"]?.string, let date = p["date"]?.string else { return nil }
            return Photo(id: id, date: date, added: p["added"]?.number ?? 0, pose: p["pose"]?.string, full: full, thumb: p["thumb"]?.string ?? full, u: p["u"]?.number, syncUid: p["syncUid"]?.string)
        }
        sort()
    }
    private func sort() { photos.sort { $0.date != $1.date ? $0.date > $1.date : $0.added > $1.added } }
    /// Written off the main thread, one after another; a newer save takes the place of one still waiting.
    private func save() {
        var o = other
        o["bodyPhotos"] = .array(photos.map { p in
            var o: [String: JSONValue] = ["id": .string(p.id), "date": .string(p.date), "added": .number(p.added), "pose": p.pose.map { .string($0) } ?? .null, "full": .string(p.full), "thumb": .string(p.thumb)]
            if let u = p.u { o["u"] = .number(u) }
            if let s = p.syncUid { o["syncUid"] = .string(s) }
            return .object(o)
        })
        let all = JSONValue.object(o), url = Store.photosURL, before = writing
        before?.cancel()
        writing = Task.detached(priority: .userInitiated) {
            await before?.value
            guard !Task.isCancelled, let d = all.encoded(), !Task.isCancelled else { return }
            try? d.write(to: url, options: .atomic)
        }
    }
    func add(_ data: Data, date: String, pose: String?) async {
        await load() // never saved over photos that weren't read yet
        let sizes = await Task.detached(priority: .userInitiated) { () -> (String, String)? in
            guard let img = UIImage(data: data), let full = Self.dataURL(img, max: 1600, q: 0.8), let thumb = Self.dataURL(img, max: 400, q: 0.7) else { return nil }
            return (full, thumb)
        }.value
        guard let (full, thumb) = sizes else { return }
        photos.append(Photo(id: "p" + Ids.new(), date: date, added: Store.nowMs, pose: pose, full: full, thumb: thumb, u: Store.nowMs))
        sort(); save()
        Task { await Account.shared.photoSync() }
    }
    func delete(_ p: Photo, remember: Bool = true) {
        photos.removeAll { $0.id == p.id }; save()
        if remember { var d = Self.deleted; d.append(p.id); Self.deleted = d; Task { await Account.shared.photoSync() } }
    }

    // MARK: Sync bookkeeping (see Account.photoSync)
    /// Photos deleted on this iPhone that the account still has to forget.
    static var deleted: [String] {
        get { UserDefaults.standard.stringArray(forKey: "setpoint-phdel") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(500)), forKey: "setpoint-phdel") }
    }
    func markSynced(_ id: String, uid: String, u: Double) {
        guard let i = photos.firstIndex(where: { $0.id == id }) else { return }
        photos[i].syncUid = uid; photos[i].u = u; save()
    }
    func updateFromCloud(_ id: String, date: String, pose: String?, u: Double, uid: String) {
        guard let i = photos.firstIndex(where: { $0.id == id }) else { return }
        photos[i].date = date; photos[i].pose = pose; photos[i].u = u; photos[i].syncUid = uid; sort(); save()
    }
    func addFromCloud(id: String, date: String, added: Double, pose: String?, u: Double, full: String, thumb: String, uid: String) {
        guard !photos.contains(where: { $0.id == id }) else { return }
        photos.append(Photo(id: id, date: date, added: added, pose: pose, full: full, thumb: thumb, u: u, syncUid: uid)); sort(); save()
    }
    /// A copy small enough for one cloud record (under about 900 KB), like the web app's.
    static func cloudCopy(_ url: String) async -> String {
        guard url.utf8.count > 900_000 else { return url }
        return await Task.detached(priority: .utility) {
            guard let img = image(url) else { return url }
            for (m, q) in [(1280.0, 0.8), (1080.0, 0.72), (900.0, 0.65)] {
                if let u = dataURL(img, max: m, q: q), u.utf8.count <= 900_000 { return u }
            }
            return dataURL(img, max: 800, q: 0.6) ?? url
        }.value
    }
    /// After a backup import replaced photos.json.
    func reload() {
        writing?.cancel(); loading?.cancel()
        loading = nil; photos = []; other = [:]
        Self.pictures.removeAllObjects()
        Task { await load() }
    }

    /// Pictures ready to show, by photo: turning one from text into a picture takes a moment, and the grid asked for
    /// all of them again on every redraw.
    private static let pictures = NSCache<NSString, UIImage>()
    static func ready(_ key: String) -> UIImage? { pictures.object(forKey: key as NSString) }
    static func picture(_ key: String, _ url: String) async -> UIImage? {
        if let ui = ready(key) { return ui }
        let ui = await Task.detached(priority: .userInitiated) { image(url).map { $0.preparingForDisplay() ?? $0 } }.value
        if let ui { pictures.setObject(ui, forKey: key as NSString) }
        return ui
    }

    nonisolated static func dataURL(_ img: UIImage, max: CGFloat, q: CGFloat) -> String? {
        let k = min(1, max / Swift.max(img.size.width, img.size.height))
        let size = CGSize(width: (img.size.width * k).rounded(), height: (img.size.height * k).rounded())
        let small = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: q).map { "data:image/jpeg;base64," + $0.base64EncodedString() }
    }
    nonisolated static func image(_ url: String) -> UIImage? {
        guard let i = url.range(of: "base64,") else { return nil }
        return Data(base64Encoded: String(url[i.upperBound...])).flatMap(UIImage.init(data:))
    }
}

/// A progress photo, made into a picture off the main thread (at once if it's been shown before).
private struct PhotoPicture<Shown: View>: View {
    let photo: PhotoLibrary.Photo
    var full = false
    @ViewBuilder let shown: (Image) -> Shown
    @State private var ui: UIImage?
    private var key: String { photo.id + (full ? "|full" : "|thumb") }
    var body: some View {
        Group {
            if let ui = PhotoLibrary.ready(key) ?? ui { shown(Image(uiImage: ui)) } else { Color.gray.opacity(0.2) }
        }
        .task(id: key) { ui = await PhotoLibrary.picture(key, full ? photo.full : photo.thumb) }
    }
}

struct PhotosSection: View {
    @State private var lib = PhotoLibrary.shared
    @State private var picks: [PhotosPickerItem] = []
    @State private var pose = "front"
    @State private var showing: PhotoLibrary.Photo?
    @State private var comparing = false
    private let cols = [GridItem(.adaptive(minimum: 96), spacing: 6)]

    var body: some View {
        Section {
            if lib.photos.isEmpty { Text("Photos stay on this iPhone and go into your backups.").foregroundStyle(.secondary) }
            else {
                LazyVGrid(columns: cols, spacing: 6) {
                    ForEach(lib.photos) { p in
                        Button { showing = p } label: {
                            ZStack(alignment: .bottomLeading) {
                                PhotoPicture(photo: p) { $0.resizable().scaledToFill() }
                                Text(Day.date(p.date), format: .dateTime.month(.abbreviated).day()).font(.brand(.caption2, .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 3).background(.ultraThinMaterial, in: Capsule()).padding(4)
                            }
                            .frame(height: 130).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: Radius.chip))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
                if lib.photos.count >= 2 { Button("Compare first and latest", systemImage: "rectangle.split.2x1") { comparing = true } }
            }
            Picker("Pose", selection: $pose) { Text("Front").tag("front"); Text("Side").tag("side"); Text("Back").tag("back") }
            PhotosPicker(selection: $picks, maxSelectionCount: 6, matching: .images) { Label("Add photos", systemImage: "photo.badge.plus") }
        } header: { Text("Progress photos") }
        .task { await lib.load() }
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for it in items { if let d = try? await it.loadTransferable(type: Data.self) { await lib.add(d, date: Day.today, pose: pose) } }
                picks = []
            }
        }
        .sheet(item: $showing) { p in PhotoViewer(photo: p) }
        .sheet(isPresented: $comparing) { CompareView(photos: lib.photos) }
    }
}

private struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let photo: PhotoLibrary.Photo
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            PhotoPicture(photo: photo, full: true) { $0.resizable().scaledToFit() }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
                .brandList()
                .navigationTitle(Day.date(photo.date).formatted(.dateTime.month(.wide).day().year()))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .bottomBar) {
                        Button("Delete", systemImage: "trash", role: .destructive) { confirm = true }
                    }
                }
                .confirmationDialog("Delete this photo?", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { PhotoLibrary.shared.delete(photo); dismiss() }
                }
        }
    }
}

private struct CompareView: View {
    @Environment(\.dismiss) private var dismiss
    let photos: [PhotoLibrary.Photo]
    @State private var a: String = ""
    @State private var b: String = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 6) { side($a); side($b) }
            }
            .padding()
            .brandList()
            .navigationTitle("Compare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { a = photos.last?.id ?? ""; b = photos.first?.id ?? "" }
        }
    }
    private func side(_ sel: Binding<String>) -> some View {
        VStack {
            if let p = photos.first(where: { $0.id == sel.wrappedValue }) {
                PhotoPicture(photo: p, full: true) { $0.resizable().scaledToFit() }.clipShape(RoundedRectangle(cornerRadius: Radius.chip))
            }
            Picker("Photo", selection: sel) {
                ForEach(photos) { p in Text(Day.date(p.date), format: .dateTime.month(.abbreviated).day().year()).tag(p.id) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
