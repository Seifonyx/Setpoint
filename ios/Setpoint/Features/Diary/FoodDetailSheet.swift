import SwiftUI

/// Tap a logged food: how much you had (the number and its unit, with the calories beside them), its protein, carbs
/// and fat against today's targets, and its vitamins and minerals. A meal or a recipe also lists what's in it, each
/// one changeable for this day. Nothing else: moving, repeating and deleting are in the ⋯ menu.
struct FoodDetailSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let food: FoodItem
    let day: String
    var kind: String? = nil
    /// A food that isn't in the diary (one of a saved day's): Save hands it back here instead of changing the diary,
    /// and the diary-only actions (move, repeat, delete…) are left out.
    var onSave: (([String: JSONValue]) -> Void)? = nil

    @State private var info: FoodInfo?
    @State private var qtyText = ""
    @FocusState private var amountFocused
    @State private var unit = ""
    @State private var opened: [String]?       // the amount and unit it opened with
    @State private var handed = false          // a saved day has been given a change from here
    @State private var factor = 1.0            // for quick adds and meals: how many of the logged amount
    @State private var live: Totals?
    @State private var parts: [MealPart] = []   // a meal's foods, as edited
    struct MealPart: Identifiable, Equatable { let id = UUID(); var raw: [String: JSONValue] }
    @State private var addingPart = false
    @State private var partsEdited = false
    @State private var loaded = false
    @State private var recipe: [String: JSONValue]?         // a recipe's ingredients for this day
    @State private var recipeEdited = false
    @State private var resetRecipe = false
    @State private var editingPart: PartJob?
    struct PartJob: Identifiable { let id = UUID(); let index: Int; let part: [String: JSONValue]; let inRecipe: Bool }
    /// Everything the totals depend on: any change to it works them out again (all of it, not a summary of it,
    /// so changing a food from 100 g to 150 g in a meal always updates the total).
    private struct Inputs: Equatable { let qtyText: String; let unit: String; let factor: Double; let parts: [MealPart]; let recipe: [String: JSONValue]?; let reset: Bool }
    @State private var meal = ""
    @State private var hasTime = false
    @State private var time = Date()
    @State private var note = ""
    @State private var rows: [NutrientRow] = []
    @State private var allNutrients = false
    @State private var confirmDelete = false
    @State private var repeating = false

    private var repeatRec: [String: JSONValue]? {
        guard let rid = food.raw["rep"]?.string else { return nil }
        return (store.root["repeats"]?.array ?? []).compactMap { $0.object }.first { $0["id"]?.string == rid }
    }
    private var isMeal: Bool { !(food.raw["mi"]?.array ?? []).isEmpty }
    private var isRecipe: Bool { food.ref?.hasPrefix("r") == true }
    private var recipeItems: [[String: JSONValue]] { (recipe?["items"]?.array ?? []).compactMap { $0.object } }
    private var byFood: Bool { food.ref != nil && info != nil && !isMeal }
    private var qty: Double? { Double(qtyText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "٫", with: ".")).flatMap { $0 > 0 ? $0 : nil } }
    private var base: Double { food.qty ?? info?.def.qty ?? 1 }
    private var shown: Totals { live ?? Totals(kcal: food.kcal, protein: food.protein, carbs: food.carbs, fat: food.fat) }

    var body: some View {
        if onSave == nil {
            NavigationStack { page }
                .keepsChanges(changed, canSave: canSave, save: save)
                .presentationDetents([.large])
                .sensoryFeedback(.selection, trigger: qtyText)
        } else {
            page.sensoryFeedback(.selection, trigger: qtyText) // opened inside a saved day's screen, with its back button
        }
    }

    /// Something you changed here isn't saved yet.
    private var changed: Bool {
        partsEdited || recipeEdited || resetRecipe || factor != 1 || (byFood && opened != nil && opened != [qtyText, unit])
    }
    private var canSave: Bool { !(isMeal && parts.isEmpty) && !(byFood && qty == nil) }

    private var page: some View {
            List {
                summary
                if isMeal { mealFoods }
                if isRecipe && recipe != nil { recipeFoods }
                if !rows.isEmpty { nutrientList }
            }
            .listSectionSpacing(14)
            .brandList()
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if onSave == nil { ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } } }
                if onSave == nil { ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if food.isPlanned && day <= Day.today { Button("Mark as eaten", systemImage: "checkmark.circle") { store.markEaten(food, on: day); dismiss() } }
                        Button(repeatRec == nil ? "Repeat this food" : "Repeating", systemImage: "repeat") { repeating = true }
                        if isMeal { Button("Split into separate foods", systemImage: "square.split.2x2") { split() } }
                        Menu("Move to", systemImage: "arrow.right") {
                            ForEach(store.meals.filter { $0.key != store.mealKey(of: food) }) { m in
                                Button(m.name) { store.move(food, to: m.key, on: day); dismiss() }
                            }
                        }
                        Divider()
                        Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis") }
                } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave).buttonStyle(.glassProminent).tint(Brand.green)
                }
            }
            .sheet(item: $editingPart) { job in
                PartAmountSheet(part: job.part) { updated in
                    if job.inRecipe {
                        var items = recipe?["items"]?.array ?? []
                        if job.index < items.count { items[job.index] = .object(updated) }
                        recipe?["items"] = .array(items); recipeEdited = true
                    } else if job.index < parts.count {
                        parts[job.index].raw = updated; partsEdited = true
                    }
                }
            }
            .navigationDestination(isPresented: $addingPart) {
                AddFoodSheet(meal: food.meal, day: day, pick: { raw in
                    var x = raw; for k in ["id", "meal", "t", "plan", "u"] { x.removeValue(forKey: k) }
                    withAnimation { parts.append(MealPart(raw: x)); partsEdited = true }
                }, title: "Add to meal", withMeals: false)
            }
            .sheet(isPresented: $repeating) { RepeatSheet(item: repeatRec?["item"]?.object ?? food.raw, existing: repeatRec) }
            .confirmationDialog("Delete \(food.displayName)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { store.delete(food, on: day); dismiss() }
            }
            .task { guard !loaded else { return }; loaded = true; await load() } // once: coming back from Add food mustn't undo what was added
            .onChange(of: store.foodsReady) { _, ready in
                guard ready else { return }
                Task { await loadInfo(); if isRecipe && !recipeEdited { await loadRecipe(saved: false) } } // calories need the food list
            }
            .task(id: Inputs(qtyText: qtyText, unit: unit, factor: factor, parts: parts, recipe: recipe, reset: resetRecipe)) { await recalc() }
    }

    private var iconKind: String { isMeal ? "meal" : isRecipe ? "recipe" : kind ?? (food.ref == nil ? "quick" : "food") }

    // MARK: Sections

    /// One card: the food, its amount on a single line (number, unit, calories), and protein, carbs and fat.
    private var summary: some View {
        let plan = store.plans[day] ?? store.plan(day)
        return Section {
            HStack(spacing: 12) {
                FoodIcon(kind: iconKind, size: 40, name: food.displayName)
                VStack(alignment: .leading, spacing: 2) {
                    Text(food.displayName).font(Brand.display(20, .bold)).lineLimit(2)
                    if !source.isEmpty { Text(source).font(.brand(.caption)).foregroundStyle(Brand.ink2) }
                }
            }
            .padding(.vertical, 6)
            .listRowBackground(Wash(color: FoodType(kind: iconKind).color))
            // the amount, on one line (not for meals and recipes: you change what's in them instead)
            if !isMeal && !isRecipe { HStack(spacing: 10) {
                Text("Amount").font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
                Spacer()
                if byFood {
                    TextField("Amount", text: $qtyText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .font(Brand.num(22, .semibold)).monospacedDigit().frame(width: 76)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Brand.card2, in: .rect(cornerRadius: Radius.chip))
                        .focused($amountFocused)
                        .accessibilityIdentifier("amount-field")
                    UnitButton(units: info?.units ?? [], unit: $unit, qtyText: $qtyText).fixedSize()
                } else {
                    Stepper(value: $factor, in: 0.25...10, step: 0.25) {
                        Text(Fmt.fraction(factor) + "×").font(Brand.num(22, .semibold)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .fixedSize()
                }
            }
            // tap anywhere on the amount's line to type it (the unit button still opens its own list)
            .contentShape(.rect)
            .onTapGesture { if byFood { amountFocused = true } }
            .accessibilityIdentifier("amount-row") }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Calories").font(.brand(.caption, .semibold)).foregroundStyle(Brand.ink2)
                    Text(Fmt.kcal(shown.kcal)).font(Brand.num(22, .semibold)).monospacedDigit().contentTransition(.numericText())
                        .accessibilityIdentifier("detail-kcal")
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                macroBar("Protein", shown.protein, plan?.protein, Brand.protein)
                macroBar("Carbs", shown.carbs, plan?.carbs, Brand.carbs)
                macroBar("Fat", shown.fat, plan?.fat, Brand.fat)
            }
            .padding(.vertical, 2)
        }
        .animation(.snappy, value: shown)
    }

    private func macroBar(_ l: LocalizedStringKey, _ g: Double, _ t: Double?, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(l).font(.brand(.caption, .semibold)).foregroundStyle(Brand.ink2)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Fmt.grams(g)) g").font(Brand.num(18, .semibold)).monospacedDigit().contentTransition(.numericText())
                if let t, t > 0 { Text("\(Int((g / t * 100).rounded()))%").font(.brand(.caption)).foregroundStyle(Brand.ink2).monospacedDigit() }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Brand.card2)
                    Capsule().fill(c).frame(width: geo.size.width * min(1, g / max(t ?? g, 1)))
                }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mealFoods: some View {
        Section {
            ForEach(parts) { p in
                let it = p.raw
                Button { if it["ref"]?.string != nil, let i = parts.firstIndex(of: p) { editingPart = PartJob(index: i, part: it, inRecipe: false) } } label: {
                IngredientRow(name: it["name"]?.string ?? String(localized: "Quick add"), amount: it["qty"]?.number.flatMap { q in it["unit"]?.string.map { Fmt.amount(q * factor, $0) } },
                              kcal: (it["kcal"]?.number ?? 0) * factor, kind: it["ref"]?.string == nil ? "quick" : "food", ref: it["ref"]?.string)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("meal-part-\(it["name"]?.string ?? "")")
                .swipeActions {
                    Button("Remove", systemImage: "minus.circle", role: .destructive) {
                        withAnimation { parts.removeAll { $0.id == p.id }; partsEdited = true }
                    }.tint(Brand.danger)
                }
            }
            .onMove { parts.move(fromOffsets: $0, toOffset: $1); partsEdited = true }
            Button { addingPart = true } label: {
                Label("Add a food", systemImage: "plus.circle.fill").foregroundStyle(Brand.green).fontWeight(.semibold)
            }
            .accessibilityIdentifier("meal-add-food")
        } header: { Text("In this meal") } footer: { if onSave == nil { Text("For this day only.") } }
    }

    /// The food chosen in the picker goes into the meal, then its amount opens so you can set how much.

    private var recipeFoods: some View {
        Section {
            ForEach(recipeItems.indices, id: \.self) { i in
                let it = recipeItems[i]
                Button { editingPart = PartJob(index: i, part: it, inRecipe: true) } label: {
                    IngredientRow(name: it["name"]?.string ?? "", amount: it["qty"]?.number.flatMap { q in it["unit"]?.string.map { Fmt.amount(q, $0) } }, kcal: it["kcal"]?.number ?? 0, ref: it["ref"]?.string)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("Remove", systemImage: "minus.circle", role: .destructive) {
                        var items = recipe?["items"]?.array ?? []; items.remove(at: i); recipe?["items"] = .array(items); recipeEdited = true
                    }.tint(Brand.danger)
                }
            }
            if food.raw["rc"] != nil || recipeEdited {
                Button("Use the saved recipe", systemImage: "arrow.uturn.backward") { resetRecipe = true; recipeEdited = false; Task { await loadRecipe(saved: true) } }
                    
            }
        } header: { Text("Ingredients") } footer: { if onSave == nil { Text("For this day only.") } }
    }

    /// Vitamins, minerals and fiber in this amount, as a share of your daily targets (most covered first).
    private var nutrientList: some View {
        let sorted = rows.sorted { pct($0) > pct($1) }
        let shownRows = allNutrients ? sorted : Array(sorted.prefix(6))
        return Section {
            ForEach(shownRows) { r in
                let p = pct(r), limit = r.goal == nil && r.hi != nil
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(r.label).font(.brand(.subheadline))
                        Spacer()
                        Text(amountText(r)).font(.brand(.footnote)).foregroundStyle(Brand.ink2).monospacedDigit()
                        Text(p > 0 ? "\(Int((p * 100).rounded()))%" : "–").font(.brand(.subheadline, .semibold)).monospacedDigit()
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Brand.card2)
                            Capsule().fill(limit ? (p > 1 ? Brand.over : Brand.ink2) : Brand.green).frame(width: g.size.width * min(1, p))
                        }
                    }
                    .frame(height: 4)
                }
                .padding(.vertical, 2)
            }
            if rows.count > 6 {
                Button(allNutrients ? "Show fewer" : "Show all \(rows.count)") { withAnimation(.snappy) { allNutrients.toggle() } }
                    .font(.brand(.subheadline, .semibold))
            }
        } header: { Text("Nutrients") } footer: { Text("Share of your daily targets.") }
    }
    private func pct(_ r: NutrientRow) -> Double { let t = r.goal ?? r.hi ?? 0; return t > 0 ? r.v / t : 0 }
    private func amountText(_ r: NutrientRow) -> String {
        (r.v >= 10 ? Int(r.v.rounded()).formatted() : r.v.formatted(.number.precision(.fractionLength(0...1)))) + " " + r.unit
    }

    // MARK: Bits

    /// Where the food comes from, in a few words.
    private var source: String {
        var s: [String] = []
        if isMeal { s.append(String(localized: "Meal · \(parts.count) foods")) }
        else if isRecipe { s.append(String(localized: "Recipe")) }
        else if info?.custom == true { s.append(String(localized: "My food")) }
        else if info?.est == true { s.append(String(localized: "Estimate")) }
        else if food.ref?.hasPrefix("u") == true { s.append("USDA") }
        else if food.ref == nil { s.append(String(localized: "Quick add")) }
        if food.isPlanned { s.append(String(localized: "Planned")) }
        if repeatRec != nil { s.append(String(localized: "Repeating")) }
        return s.joined(separator: " · ")
    }
    private var subtitle: String {
        var s = [store.meals.first { $0.key == store.mealKey(of: food) }?.name ?? ""]
        if let t = food.time { s.append(t) }
        if food.isPlanned { s.append(String(localized: "Planned")) }
        if repeatRec != nil { s.append(String(localized: "Repeating")) }
        return s.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private var gramsNow: Double? {
        guard let q = qty, let u = info?.units.first(where: { $0.label == unit }) else { return nil }
        return q * u.g
    }
    private func macro(_ l: LocalizedStringKey, _ g: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) { Circle().fill(c).frame(width: 7, height: 7); Text(l).font(.brand(.caption, .semibold)).foregroundStyle(Brand.ink2) }
            Text("\(Fmt.grams(g)) g").font(Brand.num(22, .semibold)).monospacedDigit().contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func bar(_ l: LocalizedStringKey, _ v: Double, _ t: Double, _ c: Color, _ u: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(l)
                Spacer()
                Text("\(Int((v / max(t, 1) * 100).rounded()))%").font(.brand(.body, .semibold)).monospacedDigit()
                Text("of \(Fmt.kcal(t)) \(u)").font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Brand.card2)
                    Capsule().fill(c).frame(width: g.size.width * min(1, v / max(t, 1)))
                }
            }
            .frame(height: 6)
        }
        .padding(.vertical, 2)
    }
    private func nutrient(_ l: LocalizedStringKey, _ v: Double, _ u: String) -> some View {
        LabeledContent(l) { Text("\(v.formatted(.number.precision(.fractionLength(0...1)))) \(u)").monospacedDigit() }
    }
    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.weight(.bold)).foregroundStyle(Brand.green)
                .frame(width: 48, height: 48).background(Brand.greenSoft, in: Circle())
        }
        .buttonStyle(.plain)
    }
    /// − / +: by one unit for countable units, by a quarter of the usual amount for grams.
    private func bump(_ dir: Double) {
        if byFood {
            let q = qty ?? base
            let step = unit == "g" || unit == "ml" ? max(5, (base / 4).rounded()) : (q < 1 || (q.truncatingRemainder(dividingBy: 1) != 0) ? 0.5 : 1)
            let v = max(step, q + dir * step)
            qtyText = v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
        } else {
            factor = max(0.25, ((factor + dir * 0.25) * 4).rounded() / 4)
        }
    }
    private func setMultiple(_ m: Double) {
        if byFood { qtyText = (base * m).formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) }
        else { factor = m }
    }

    private func load() async {
        meal = store.mealKey(of: food)
        note = food.note ?? ""
        if let t = food.time {
            let p = t.split(separator: ":").compactMap { Int($0) }
            if p.count == 2, let d = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: Date()) { time = d; hasTime = true }
        }
        parts = (food.raw["mi"]?.array ?? []).compactMap { $0.object }.map { MealPart(raw: $0) }
        if isRecipe { await loadRecipe(saved: false) }
        await loadInfo()
    }
    /// The food's units and usual amount. Tried again once the food list has loaded, if it wasn't ready yet.
    private func loadInfo() async {
        guard info == nil, !isMeal, let ref = food.ref, let i = await store.engineRef.food(ref, meal: food.meal) else { return }
        info = i
        if let u = food.unit, !i.units.contains(where: { $0.label == u }), let g = food.raw["g"]?.number, g > 0, i.units.contains(where: { $0.label == "g" }) {
            // logged in a unit this food doesn't have any more: show the same weight in grams, so nothing changes by itself
            qtyText = UnitList.text(g.rounded()); unit = "g"
        } else {
            qtyText = (food.qty ?? i.def.qty).formatted(.number.precision(.fractionLength(0...3)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
            unit = food.unit ?? i.def.unit
        }
        opened = [qtyText, unit]
    }
    private func loadRecipe(saved: Bool) async {
        var raw = food.raw
        if saved { raw.removeValue(forKey: "rc") }
        recipe = await store.engineRef.recipeOf(raw)
    }
    /// The item as it would be saved: new amount, then (for recipes) this day's ingredients.
    private func edited() async -> [String: JSONValue] {
        var raw = food.raw
        if byFood, let q = qty, q != food.qty || unit != food.unit, let r = await store.engineRef.reamount(raw, qty: q, unit: unit) { raw = r }
        if isRecipe && (recipeEdited || resetRecipe) {
            if let r = await store.engineRef.applyRecipe(raw, recipeEdited ? recipe : nil) { raw = r }
        }
        return raw
    }
    private func recalc() async {
        let r = await edited()
        // inside a saved day: each change goes back to the day as you make it, so going back (or swiping the day down)
        // never loses it. The day has its own Save.
        if let onSave, canSave, changed || handed { handed = true; onSave(finished(r)) }
        guard !Task.isCancelled else { return }
        if isRecipe && (recipeEdited || resetRecipe) {
            live = Totals(kcal: r["kcal"]?.number ?? 0, protein: r["protein"]?.number ?? 0, carbs: r["carbs"]?.number ?? 0, fat: r["fat"]?.number ?? 0)
        } else if byFood, let q = qty, let m = await store.engineRef.macros(food.ref!, qty: q, unit: unit) {
            live = Totals(kcal: m.kcal, protein: m.protein, carbs: m.carbs, fat: m.fat)
        } else if isMeal {
            live = Self.sum(scaledParts)
        } else if !byFood {
            live = Totals(kcal: food.kcal * factor, protein: food.protein * factor, carbs: food.carbs * factor, fat: food.fat * factor)
        }
        // the calories above follow every key you press; the long list of nutrients once you stop for a moment
        if !rows.isEmpty { try? await Task.sleep(for: .milliseconds(180)) }
        guard !Task.isCancelled else { return }
        let list = await store.engineRef.itemNutrientRows(r)
        guard !Task.isCancelled else { return }
        let k = byFood ? 1 : factor
        rows = list.map { NutrientRow(key: $0.key, label: $0.label, unit: $0.unit, v: $0.v * k, goal: $0.goal, hi: $0.hi) }
    }

    /// A meal's foods at the amount being saved (rounded the way they're stored).
    private var scaledParts: [[String: JSONValue]] {
        parts.map { p in
            var x = p.raw
            for k in ["kcal", "protein", "carbs", "fat", "g", "qty"] {
                if let v = x[k]?.number { x[k] = .number(k == "qty" || k == "g" ? (v * factor * 1000).rounded() / 1000 : (v * factor).rounded()) }
            }
            return x
        }
    }
    private static func sum(_ items: [[String: JSONValue]]) -> Totals {
        items.reduce(into: Totals()) { t, x in t.kcal += x["kcal"]?.number ?? 0; t.protein += x["protein"]?.number ?? 0; t.carbs += x["carbs"]?.number ?? 0; t.fat += x["fat"]?.number ?? 0 }
    }

    /// The food as it's saved: a meal's foods (or a quick add's calories) at the amount chosen.
    private func finished(_ item: [String: JSONValue]) -> [String: JSONValue] {
        var raw = item
        guard isMeal || !byFood, factor != 1 || partsEdited else { return raw }
        // a meal's total is always the sum of its foods as saved, so the two can't disagree
        let s: Totals
        if isMeal { let mi = scaledParts; raw["mi"] = .array(mi.map { .object($0) }); raw["adj"] = .bool(true); s = Self.sum(mi) } // adjusted for this day, like the web app
        else { s = Totals(kcal: food.kcal * factor, protein: food.protein * factor, carbs: food.carbs * factor, fat: food.fat * factor) }
        raw["kcal"] = .number(min(10000, s.kcal.rounded())); raw["protein"] = .number(s.protein.rounded())
        raw["carbs"] = .number(s.carbs.rounded()); raw["fat"] = .number(s.fat.rounded())
        return raw
    }

    private func save() {
        Task {
            let raw = finished(await edited())
            if raw != food.raw || onSave != nil { // (a saved day may already have an earlier change from here)
                if let onSave { onSave(raw) } else { store.replace(food, with: raw, on: day) }
            }
            dismiss()
        }
    }
    /// A meal logged as one entry becomes its foods, each on its own.
    private func split() {
        let items: [[String: JSONValue]] = parts.map { var x = $0.raw; x["meal"] = .string(store.mealKey(of: food)); x.removeValue(forKey: "id"); if let t = food.time { x["t"] = .string(t) }; return x }
        store.delete(food, on: day)
        store.add(items, to: day, label: String(localized: "Split into \(items.count) foods"))
        dismiss()
    }
}

/// Where a food's calories come from: protein, carbs and fat as a small ring.
struct MacroDonut: View {
    let p: Double, c: Double, f: Double
    var body: some View {
        let kp = p * 4, kc = c * 4, kf = f * 9, t = max(kp + kc + kf, 0.0001)
        ZStack {
            Circle().stroke(Brand.card2, lineWidth: 10)
            if kp + kc + kf > 0 {
                seg(0, kp / t, Brand.protein)
                seg(kp / t, (kp + kc) / t, Brand.carbs)
                seg((kp + kc) / t, 1, Brand.fat)
            }
        }
        .padding(5)
        .accessibilityHidden(true)
    }
    private func seg(_ a: Double, _ b: Double, _ col: Color) -> some View {
        Circle().trim(from: a + 0.006, to: max(a + 0.006, b - 0.006)).stroke(col, style: StrokeStyle(lineWidth: 10, lineCap: .butt)).rotationEffect(.degrees(-90))
    }
}

/// Change the amount of one food inside a logged meal or recipe (this day only).
struct PartAmountSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let part: [String: JSONValue]
    let done: ([String: JSONValue]) -> Void
    @State private var units: [FoodUnit] = []
    @State private var qtyText = ""
    @State private var unit = ""
    @State private var kcal: Double?
    @State private var opened: [String]?       // the amount and unit it opened with
    @FocusState private var amountFocused

    private var qty: Double? { Double(qtyText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "٫", with: ".")).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        TextField("Amount", text: $qtyText).keyboardType(.decimalPad).font(Brand.num(28, .semibold)).monospacedDigit().frame(maxWidth: 120)
                            .focused($amountFocused)
                            .accessibilityIdentifier("part-amount")
                        Spacer(minLength: 0)
                        UnitButton(units: units, unit: $unit, qtyText: $qtyText)
                    }
                    .contentShape(.rect)
                    .onTapGesture { amountFocused = true } // anywhere on the line types the amount
                    if let k = kcal { LabeledContent("Calories") { Text("\(Fmt.kcal(k)) kcal").monospacedDigit().contentTransition(.numericText()) } }
                } header: { Text(part["name"]?.string ?? "") }
            }
            .brandList()
            .navigationTitle("Amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: save).disabled(qty == nil).buttonStyle(.glassProminent).tint(Brand.green) }
            }
            .task {
                guard let ref = part["ref"]?.string, let info = await store.engineRef.food(ref, meal: "lunch") else { return }
                units = info.units
                let fmt = { (v: Double) in v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) }
                let saved = part["unit"]?.string ?? info.def.unit, q = part["qty"]?.number ?? info.def.qty, g = part["g"]?.number ?? 0
                if info.units.contains(where: { $0.label == saved }) {
                    unit = saved; qtyText = fmt(q)
                } else if g > 0, q > 0, let same = info.units.first(where: { $0.label.hasPrefix(saved) && abs($0.g * q - g) <= g * 0.02 }) {
                    // the food's list names it more fully ("medium" → "medium (7" to 7-7/8" long)"), same weight
                    unit = same.label; qtyText = fmt(q)
                } else if g > 0, info.units.contains(where: { $0.label == "g" }) {
                    // a unit this food doesn't have (any more): the same weight in grams, so the calories don't jump
                    unit = "g"; qtyText = UnitList.text(g.rounded())
                } else {
                    unit = info.def.unit; qtyText = fmt(info.def.qty)
                }
                opened = [qtyText, unit]
            }
            .task(id: "\(qtyText)|\(unit)") {
                guard let ref = part["ref"]?.string, let q = qty, !unit.isEmpty else { return }
                kcal = await store.engineRef.macros(ref, qty: q, unit: unit)?.kcal
            }
        }
        .keepsChanges(opened != nil && opened != [qtyText, unit], canSave: qty != nil, save: save)
        .presentationDetents([.height(280)])
    }
    private func save() {
        guard let q = qty else { return }
        Task {
            var raw = part
            if raw["meal"] == nil { raw["meal"] = .string("lunch") } // reamount needs a full item; recipe ingredients keep only their own fields
            if var r = await store.engineRef.reamount(raw, qty: q, unit: unit) {
                if part["meal"] == nil { r.removeValue(forKey: "meal") }
                done(r)
            }
            dismiss()
        }
    }
}

/// A flat, faint tint of the food's colour behind its name: no blur, no glow.
struct Wash: View {
    let color: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack { Brand.card; color.opacity(scheme == .dark ? 0.14 : 0.10) }
            .overlay(TopSheen())
    }
}
