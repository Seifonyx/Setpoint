import SwiftUI
import UIKit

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
            PhotoCamera(title: "Nutrition label") { i in camera = false; if let i { again(i) } }
        }
        .choosesPhoto($choosing) { again($0) }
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
