import PhotosUI
import SwiftUI

struct PlateBox: Identifiable { let id = UUID(); let image: UIImage }

/// Snap your plate: Gemini names the foods in the photo and judges how much of each there is, each one becomes a food
/// from Setpoint's own list (which is where the calories come from), and you check them before they're added.
struct PlateSheet: View {
    @State var image: UIImage
    let meal: String
    let day: String
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var foods: [Plated] = []
    @State private var looking = true
    @State private var trouble: PlateAI.Trouble?
    @State private var note = ""             // what you told it about the photo
    @State private var told = ""             // the note this answer already knows
    @State private var turn = 0              // each time it looks
    @State private var amounting: Place?     // the food whose amount is open
    @State private var swapping: Swap?       // the food being changed for another
    @State private var adding = false
    @State private var camera = false
    @State private var choosing = false
    @State private var chosen: PhotosPickerItem?
    @State private var newKey = false
    @FocusState private var telling: Bool

    /// One food on the plate, as it stands on the page.
    struct Plated: Identifiable {
        let id = UUID()
        var said: String                       // what Gemini called it
        var find: String
        var sure = "yes"
        var weighed = false
        var spot: CGPoint?                     // where it is in the photo, 0 to 1
        var hits: [PlateHit] = []              // what it could be, best first
        var hit: PlateHit?                     // what it is; nil: the list doesn't have it, yours to choose
        var raw: [String: JSONValue]?          // chosen ready-made (a quick add): added as it is
        var qty: Double = 1
        var on = true
        var name: String { hit?.name ?? raw?["name"]?.string ?? said }
        var known: Bool { hit != nil || raw != nil }
        /// Calories, protein, carbs and fat at this amount, rounded as the diary rounds them.
        var sums: [Double] {
            if let hit { return hit.per.map { ($0 * qty).rounded() } }
            return ["kcal", "protein", "carbs", "fat"].map { raw?[$0]?.number ?? 0 }
        }
    }
    struct Place: Identifiable, Hashable { let id: UUID }
    struct Swap: Identifiable, Hashable { let id: UUID }

    var body: some View {
        NavigationStack {
            List {
                Section { picture }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if let trouble { troubled(trouble) }
                else if !looking {
                    if foods.isEmpty { nothing } else { plate }
                    more
                }
            }
            .brandList()
            .contentMargins(.top, 8, for: .scrollContent)
            .navigationTitle("Your plate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } } }
            .safeAreaInset(edge: .bottom) { if !picked.isEmpty && !looking { addButton } }
            .navigationDestination(item: $amounting) { p in
                if let f = foods.first(where: { $0.id == p.id }), let h = f.hit {
                    FoodAmountView(foodID: h.id, meal: meal, day: day, done: { amounting = nil }, pick: { raw in Task { await put(raw, at: p.id) } }, start: (f.qty, h.unit))
                }
            }
            .navigationDestination(item: $swapping) { p in
                AddFoodSheet(meal: meal, day: day, pick: { raw in swapping = nil; Task { await put(raw, at: p.id) } },
                             title: "Change food", withMeals: false, find: foods.first { $0.id == p.id }?.find ?? "")
            }
            .navigationDestination(isPresented: $adding) {
                AddFoodSheet(meal: meal, day: day, pick: { raw in adding = false; Task { await put(raw, at: nil) } }, title: "Add food", withMeals: false)
            }
            .task(id: turn) { await look() }
            .sensoryFeedback(.success, trigger: looking) { old, new in old && !new && !foods.isEmpty }
        }
        .keepsChanges(!foods.isEmpty, canSave: false) // the photo isn't kept, so a stray swipe would lose what it found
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
        .sheet(isPresented: $newKey) { NavigationStack { PlateSetup { newKey = false; retry() } } }
    }

    // MARK: The photo, with a number on each food

    private var picture: some View {
        Color.clear.frame(height: looking ? 340 : 250)
            .overlay {
                GeometryReader { g in
                    let s = image.size, k = max(g.size.width / max(s.width, 1), g.size.height / max(s.height, 1))
                    Image(uiImage: image).resizable().frame(width: s.width * k, height: s.height * k)
                        .position(x: g.size.width / 2, y: g.size.height / 2)
                        .accessibilityHidden(true)
                    if !looking {
                        ForEach(Array(foods.enumerated()), id: \.element.id) { i, f in
                            if let p = f.spot, f.on {
                                // (the photo fills the box, so its edges are cut off: a number there is kept inside)
                                Number(i + 1)
                                    .position(x: Self.along(p.x, s.width * k, in: g.size.width), y: Self.along(p.y, s.height * k, in: g.size.height))
                                    .transition(.scale.combined(with: .opacity))
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                .environment(\.layoutDirection, .leftToRight) // a photo doesn't turn around in Arabic
            }
            .overlay(alignment: .bottom) {
                if looking {
                    HStack(spacing: 10) { ProgressView(); Text("Looking at your plate…").font(.brand(.subheadline, .semibold)) }
                        .padding(.horizontal, 16).padding(.vertical, 10).glassEffect(.regular, in: .capsule).padding(14)
                        .accessibilityElement(children: .combine)
                }
            }
            .clipShape(.rect(cornerRadius: Radius.card))
    }
    /// Where a point of the photo (0 to 1) shows in a box it fills, kept 20 pt inside its edges.
    private static func along(_ p: CGFloat, _ photo: CGFloat, in box: CGFloat) -> CGFloat {
        let at: CGFloat = box / 2 + (p - 0.5) * photo
        return min(max(at, 20), box - 20)
    }
    private struct Number: View {
        let n: Int
        init(_ n: Int) { self.n = n }
        var body: some View {
            Text(n, format: .number).font(Brand.num(15, .bold)).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(Brand.green, in: Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        }
    }

    // MARK: What it found

    private var plate: some View {
        Section {
            ForEach(Array(foods.enumerated()), id: \.element.id) { i, f in
                PlateRow(number: i + 1, food: f,
                         tick: { change(f.id) { $0.on.toggle() } },
                         amount: { amounting = Place(id: f.id) },
                         step: { up in change(f.id) { $0.qty = Self.stepped($0.qty, by: $0.hit?.step ?? 1, up: up) } },
                         pick: { h in change(f.id) { $0.hit = h; $0.raw = nil; $0.qty = h.qty; $0.sure = "yes"; $0.on = true } },
                         search: { swapping = Swap(id: f.id) })
            }
            .onDelete { at in withAnimation(.snappy) { foods.remove(atOffsets: at) } }
        } header: { Text("On your plate") } footer: {
            Text("The amounts are judged from the photo. Calories come from Setpoint's food list.")
        }
    }
    @ViewBuilder private var more: some View {
        Section {
            Button { adding = true } label: { Label("Something missing? Add it", systemImage: "plus") }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                TextField("Tell it more: fried in ghee, I ate half…", text: $note, axis: .vertical)
                    .lineLimit(1...3).focused($telling).accessibilityIdentifier("plate-note")
                Button("Look again") { telling = false; retry() }
                    .buttonStyle(.borderless).font(.brand(.body, .semibold)).foregroundStyle(canTell ? Brand.green : Brand.ink2).disabled(!canTell)
            }
        }
    }
    private var canTell: Bool { let t = note.trimmingCharacters(in: .whitespacesAndNewlines); return !t.isEmpty && t != told }

    private var picked: [Plated] { foods.filter { $0.on && $0.known } }
    private var addButton: some View {
        let kcal = Fmt.kcal(picked.reduce(0) { $0 + $1.sums[0] })
        return Button { Task { await add() } } label: {
            Text(picked.count == 1 ? LocalizedStringKey("Add 1 food · \(kcal) kcal") : LocalizedStringKey("Add \(picked.count) foods · \(kcal) kcal"))
                .font(.brand(.headline)).monospacedDigit().contentTransition(.numericText()).frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.glassProminent).tint(Brand.green)
        .padding(.horizontal, 16).padding(.bottom, 8)
        .accessibilityIdentifier("plate-add")
    }

    // MARK: When it can't

    private var nothing: some View {
        Section {
            says("No food in this photo", "Try a closer photo from above, in good light.")
            otherPhoto
        }
    }
    @ViewBuilder private func troubled(_ t: PlateAI.Trouble) -> some View {
        Section {
            switch t {
            case .offline: says("You're offline", "Plate photos need the internet.")
            case .limit: says("That's all for today", "Google's free limit is used up. It starts again tomorrow.")
            case .key: says("Google didn't accept your key", "It may have been deleted. Get a new one, it's free.")
            case .region: says("Not available where you are", "Google doesn't offer Gemini for free in this country.")
            case .busy: says("Google is busy", "Try again in a minute.")
            case .unreadable: says("That didn't work", "The answer made no sense. Try again, or another photo.")
            }
            if t == .key {
                Button { newKey = true } label: { Label("Change the key", systemImage: "key") }
            } else if t != .limit && t != .region {
                Button { retry() } label: { Label("Try again", systemImage: "arrow.clockwise") }
            }
            if t == .unreadable { otherPhoto }
            Button { adding = true } label: { Label("Search for the food", systemImage: "magnifyingglass") }
        }
    }
    @ViewBuilder private var otherPhoto: some View {
        Button { camera = true } label: { Label("Take another photo", systemImage: "camera") }
        Button { choosing = true } label: { Label("Choose a photo", systemImage: "photo") }
    }
    private func says(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.brand(.headline))
            Text(text).font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
        }
        .padding(.vertical, 4)
    }

    // MARK: Work

    private func again(_ i: UIImage) { image = i; note = ""; retry() }
    private func retry() { withAnimation(.snappy) { trouble = nil; looking = true }; turn += 1 }

    private func look() async {
        guard looking else { return } // (it runs again on coming back from a pushed page)
        let say = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            var waited = 0
            while !store.foodsReady && waited < 75 { try await Task.sleep(for: .milliseconds(200)); waited += 1 }
            let found = try await PlateAI.look(image, note: say, engine: store.engineRef)
            try Task.checkCancellation()
            withAnimation(.snappy) {
                foods = found.map { f in
                    Plated(said: f.name, find: f.find, sure: f.sure, weighed: f.weighed,
                           spot: f.x.flatMap { x in f.y.map { CGPoint(x: x / 1000, y: $0 / 1000) } },
                           hits: f.hits, hit: f.hits.first, qty: f.hits.first?.qty ?? 1)
                }
                told = say; trouble = nil; looking = false
            }
        } catch let t as PlateAI.Trouble {
            withAnimation(.snappy) { foods = []; trouble = t; looking = false }
        } catch {} // the page was closed, or another photo is being looked at
    }

    private func change(_ id: UUID, _ how: (inout Plated) -> Void) {
        guard let i = foods.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy) { how(&foods[i]) }
    }
    /// A food chosen by hand: in place of one that's there (at), or one more.
    private func put(_ raw: [String: JSONValue], at id: UUID?) async {
        let unit = raw["unit"]?.string ?? "g", qty = raw["qty"]?.number ?? 1
        var hit: PlateHit?
        if let ref = raw["ref"]?.string { hit = await store.engineRef.plateHit(ref, qty: qty, unit: unit) }
        let name = raw["name"]?.string ?? ""
        withAnimation(.snappy) {
            if let id, let i = foods.firstIndex(where: { $0.id == id }) {
                foods[i].hit = hit; foods[i].raw = hit == nil ? raw : nil
                foods[i].qty = qty; foods[i].sure = "yes"; foods[i].on = true
            } else {
                foods.append(Plated(said: name, find: name, hits: hit.map { [$0] } ?? [], hit: hit, raw: hit == nil ? raw : nil, qty: qty))
                trouble = nil
            }
        }
    }
    /// Up or down to the next round amount (185 g goes to 200 or 175, not 210 or 160).
    static func stepped(_ q: Double, by step: Double, up: Bool) -> Double {
        let n = q / step
        return max(step, (up ? (n + 0.001).rounded(.down) + 1 : (n - 0.001).rounded(.up) - 1) * step)
    }
    private func add() async {
        var items: [[String: JSONValue]] = []
        for f in picked {
            if let h = f.hit, let raw = await store.engineRef.item(h.id, qty: f.qty, unit: h.unit, meal: meal) { items.append(raw) }
            else if let raw = f.raw { items.append(raw) }
        }
        guard !items.isEmpty else { return }
        store.add(items, to: day, label: items.count == 1 ? String(localized: "Added \(picked[0].name)") : String(localized: "Added \(items.count) foods"))
        dismiss()
    }
}

/// A food on the plate: what it is and its calories, with its amount and what else it could be under it.
private struct PlateRow: View {
    let number: Int
    let food: PlateSheet.Plated
    let tick: () -> Void
    let amount: () -> Void
    let step: (Bool) -> Void
    let pick: (PlateHit) -> Void
    let search: () -> Void
    @Environment(Store.self) private var store
    @State private var amountText = ""

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: food.known ? tick : search) {
                Image(systemName: food.known && food.on ? "checkmark.circle.fill" : "circle").font(.title2)
                    .foregroundStyle(food.known && food.on ? Brand.green : Brand.ink2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(food.name))
            .accessibilityValue(food.known && food.on ? Text("Picked") : Text("Not picked"))
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if food.spot != nil { Text(number, format: .number).font(Brand.num(16, .bold)).foregroundStyle(Brand.green) }
                    Text(food.name).font(.brand(.body, .semibold)).lineLimit(2)
                    Spacer(minLength: 4)
                    if food.known {
                        VStack(alignment: .trailing, spacing: 5) {
                            Text(Fmt.kcal(food.sums[0])).font(Brand.num(18, .semibold)).monospacedDigit().contentTransition(.numericText())
                            MacroSplit(p: food.sums[1], c: food.sums[2], f: food.sums[3]).frame(width: 40, height: 4)
                        }
                    }
                }
                if let hint { Text(hint).font(.brand(.footnote)).foregroundStyle(food.known && food.sure == "yes" ? Brand.ink2 : Brand.amber) }
                if food.known { controls } else {
                    Button(action: search) { Text("Choose a food").font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.green) }.buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
        .opacity(food.on ? 1 : 0.55)
        .task(id: "\(food.qty)|\(food.hit?.unit ?? "")") {
            guard let h = food.hit else { amountText = ""; return }
            amountText = await store.engineRef.amountText(food.qty, h.unit)
        }
    }

    private var hint: LocalizedStringKey? {
        if !food.known { return "Not in the food list" }
        if food.sure == "no" { return "A guess: check what it is" }
        if food.sure == "maybe" { return "Not sure about this one" }
        if food.weighed { return "Weight read from the scale" }
        return nil
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if food.hit != nil {
                HStack(spacing: 0) {
                    stepButton("minus", "Less") { step(false) }
                    Button(action: amount) {
                        Text(amountText.isEmpty ? " " : amountText).font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.ink)
                            .lineLimit(1).minimumScaleFactor(0.8).frame(minWidth: 56, minHeight: 36).contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint(Text("Changes the amount"))
                    stepButton("plus", "More") { step(true) }
                }
                .background(Brand.card2, in: Capsule())
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(food.hits.filter { $0.id != food.hit?.id }, id: \.id) { h in Button(h.name) { pick(h) } }
                Button("Something else…", systemImage: "magnifyingglass", action: search)
            } label: {
                Label("Change", systemImage: "arrow.left.arrow.right").labelStyle(.titleAndIcon)
                    .font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.ink2).frame(minHeight: 36)
            }
            .buttonStyle(.borderless)
        }
    }
    private func stepButton(_ icon: String, _ label: LocalizedStringKey, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.footnote.weight(.bold)).foregroundStyle(Brand.ink).frame(width: 40, height: 36).contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier("plate-\(icon)-\(number)")
    }
}

/// Turning plate photos on: where they go, and your own free key. Also in You › Settings, to change or remove it.
struct PlateSetup: View {
    /// Turned on (and closed) from here; nil inside Settings.
    var done: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var checking = false
    @State private var wrong: LocalizedStringKey?
    @State private var on = PlateAI.isOn

    private var typed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                point("camera.viewfinder", "Google's Gemini names the foods in your photo and judges how much there is. The calories come from Setpoint's own food list.")
                point("paperplane", "Only the photo is sent, with anything you write about it. Never your diary, or where the photo was taken.")
                point("eye", "It's free, and in return Google may use your photos to improve its products. People there may see them, so keep faces and papers out.")
                point("person", "Google asks that you're 18 or over.")
            } header: { Text("How it works") }
            if on {
                Section {
                    Label { Text("Plate photos are on").font(.brand(.body, .semibold)) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.green) }
                    Button("Turn off and remove the key", role: .destructive) { PlateAI.turnOff(); withAnimation(.snappy) { on = false } }
                }
            }
            Section {
                Link(destination: PlateAI.keyPage) { Label("Get a free key from Google", systemImage: "key") }
                HStack {
                    SecureField("Paste your key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("plate-key").onSubmit(save)
                    if checking { ProgressView() }
                    else if key.isEmpty { Button("Paste") { key = UIPasteboard.general.string ?? "" }.buttonStyle(.borderless).font(.brand(.body, .semibold)).foregroundStyle(Brand.green) }
                }
                if let wrong { Text(wrong).font(.brand(.footnote)).foregroundStyle(Brand.danger) }
            } header: { Text(on ? "A different key" : "Your key") } footer: {
                Text("Sign in with Google, choose Create API key and copy it. It's kept on this iPhone only.")
            }
        }
        .brandList()
        .navigationTitle("Plate photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if done != nil { ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) {
                Button(on ? "Save" : "Turn on", action: save).disabled(typed.isEmpty || checking).buttonStyle(.glassProminent).tint(Brand.green)
            }
        }
        .onChange(of: key) { wrong = nil }
    }
    private func point(_ icon: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).font(.brand(.subheadline)) } icon: { Image(systemName: icon).foregroundStyle(Brand.green) }
    }
    private func save() {
        let k = typed
        guard !k.isEmpty, !checking else { return }
        checking = true; wrong = nil
        Task {
            do {
                try await PlateAI.check(k)
                PlateAI.turnOn(k)
                key = ""
                withAnimation(.snappy) { on = true }
                done?()
            } catch PlateAI.Trouble.key { wrong = "Google didn't accept this key. A new one can take a minute to start working." }
            catch PlateAI.Trouble.offline { wrong = "You're offline. The key has to be checked first." }
            catch { wrong = "Couldn't check the key. Try again in a minute." }
            checking = false
        }
    }
}
