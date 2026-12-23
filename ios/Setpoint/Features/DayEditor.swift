import SwiftUI

/// A day you build yourself, like a meal but for the whole day: a name, then the foods for each meal, each at its
/// amount. Kept with your saved days, ready to add to any day in one go. Open a saved day to change it, put it in your
/// diary, or delete it. (Plan my day can also build one for you, and the Diary can save one: ⋯ › Save as a day.)
struct DayEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// nil: a new day
    let day: SavedDay?
    @State private var name = ""
    /// The day's foods as they'd be logged, each with its "meal" and an "id" of its own while you edit.
    @State private var items: [[String: JSONValue]] = []
    @State private var original: [AnyHashable]?     // as it opened: a swipe down asks first once this has changed
    @State private var loading = false
    @State private var picking: Pick?
    @State private var editing: Part?
    @State private var opened: Opened?
    @State private var adding: Adding?
    @State private var confirmDelete = false
    @State private var busy = false
    struct Pick: Identifiable, Hashable { let id: String } // the meal a food is being added to
    struct Part: Identifiable { let id = UUID(); let index: Int; let item: [String: JSONValue] }
    /// A meal or recipe in the day, opened like in the Diary (what's in it, each one changeable), on this same screen
    /// with a back button rather than as one more sheet on top.
    struct Opened: Identifiable, Hashable { static func == (a: Opened, b: Opened) -> Bool { a.id == b.id }; func hash(into h: inout Hasher) { h.combine(id) }
        let id = UUID(); let index: Int; let food: FoodItem }
    struct Adding: Identifiable { let id = UUID(); let plan: DayPlanResult }

    private var fields: [AnyHashable] { [name, items] }
    private var canSave: Bool { !named.isEmpty && !items.isEmpty && !busy && !loading }
    private var total: Totals {
        items.reduce(into: Totals()) { t, x in t.kcal += x["kcal"]?.number ?? 0; t.protein += x["protein"]?.number ?? 0; t.carbs += x["carbs"]?.number ?? 0; t.fat += x["fat"]?.number ?? 0 }
    }
    private var named: String { name.trimmingCharacters(in: .whitespaces) }
    private var target: DayPlan? { store.plans[Day.today] ?? store.plan(Day.today) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    WordsField(label: "Name", text: $name, placeholder: "e.g. A training day")
                } header: { Text("Day") }
                Section {
                    HStack(spacing: 14) {
                        stat("Calories", Fmt.kcal(total.kcal))
                        stat("Protein", "\(Fmt.grams(total.protein)) g")
                        stat("Carbs", "\(Fmt.grams(total.carbs)) g")
                        stat("Fat", "\(Fmt.grams(total.fat)) g")
                    }
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("day-totals")
                } header: { Text("Totals") }
                ForEach(store.meals) { m in
                    Section {
                        let idx = items.indices.filter { items[$0]["meal"]?.string == m.key }
                        ForEach(idx, id: \.self) { i in
                            let it = items[i]
                            let isMeal = !(it["mi"]?.array ?? []).isEmpty // a saved meal logged as one: the meal icon, like the Diary
                            Button { open(i, it) } label: {
                                IngredientRow(name: it["name"]?.string ?? "", amount: it["qty"]?.number.flatMap { q in it["unit"]?.string.map { Fmt.amount(q, $0) } },
                                              kcal: it["kcal"]?.number ?? 0, kind: isMeal ? "meal" : "food", ref: isMeal ? nil : it["ref"]?.string)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("day-food")
                            .accessibilityValue(isMeal ? Text("Meal") : Text(verbatim: ""))
                            .swipeActions { Button("Remove", systemImage: "minus.circle", role: .destructive) { withAnimation { _ = items.remove(at: i) } }.tint(Brand.danger) }
                        }
                        Button { picking = Pick(id: m.key) } label: {
                            Label("Add a food", systemImage: "plus.circle.fill").foregroundStyle(Brand.green).fontWeight(.semibold)
                        }
                        .accessibilityIdentifier("day-add-\(m.key)")
                    } header: { Text(m.name) }
                }
                if loading { Section { SkeletonRows(count: 3) } }
                if day != nil {
                    Section {
                        Button { Task { await addToDiary() } } label: { Label("Add to diary", systemImage: "calendar.badge.plus") }
                            .disabled(items.isEmpty || busy)
                        Button("Delete day", role: .destructive) { confirmDelete = true }.foregroundStyle(Brand.danger)
                    }
                }
            }
            .brandList()
            .navigationTitle(day == nil ? "New day" : "Edit day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(!canSave).buttonStyle(.glassProminent).tint(Brand.green)
                }
            }
            .navigationDestination(item: $picking) { p in
                // the same Add food as the Diary's +, choosing foods for this meal of the day
                AddFoodSheet(meal: p.id, day: Day.today, pick: { raw in
                    var x = raw; for k in ["t", "plan", "u", "rep"] { x.removeValue(forKey: k) }
                    x["meal"] = .string(p.id); x["id"] = .string(Ids.new())
                    withAnimation { items.append(x) }
                }, title: LocalizedStringKey(store.meals.first { $0.key == p.id }?.name ?? ""))
            }
            .sheet(item: $editing) { p in
                PartAmountSheet(part: p.item) { updated in
                    guard p.index < items.count else { return }
                    var x = updated; x["meal"] = p.item["meal"]; x["id"] = p.item["id"] // it stays in its meal
                    items[p.index] = x
                }
            }
            .navigationDestination(item: $opened) { o in
                FoodDetailSheet(food: o.food, day: Day.today, onSave: { updated in
                    guard o.index < items.count, items[o.index]["id"] == o.food.raw["id"] else { return }
                    var x = updated; x["meal"] = o.food.raw["meal"]; x["id"] = o.food.raw["id"] // it stays in its meal
                    items[o.index] = x
                })
            }
            .sheet(item: $adding) { a in AddPlanSheet(plan: a.plan) }
            .confirmationDialog("Delete this day?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let d = day { SavedDays.delete(d.id, store) }; dismiss() }
            }
            .task { await load() }
        }
        .keepsChanges(original != nil && fields != original, canSave: canSave) { Task { await save() } }
    }

    /// A meal (its foods) or a recipe (its ingredients) opens in full; any other food just asks for its amount.
    private func open(_ i: Int, _ it: [String: JSONValue]) {
        let meal = !(it["mi"]?.array ?? []).isEmpty, recipe = it["ref"]?.string?.hasPrefix("r") == true
        if meal || recipe { opened = Opened(index: i, food: FoodItem(raw: it)) }
        else { editing = Part(index: i, item: it) }
    }

    private func stat(_ l: LocalizedStringKey, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.brand(.caption2, .semibold)).foregroundStyle(Brand.ink2)
            Text(v).font(Brand.num(18, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A saved day's foods, as they'd be logged: one saved from the Diary keeps each food exactly; one from Plan my day
    /// looks each food up again at its amount.
    private func load() async {
        guard original == nil, !loading else { return }
        guard let d = day else { original = fields; return }
        name = d.name
        loading = true
        var out: [[String: JSONValue]] = []
        for m in d.plan.meals where m.on {
            for it in m.items {
                var raw = it.raw?.object
                if raw == nil { raw = await store.engineRef.item(it.ref, qty: it.qty, unit: it.unit, meal: m.meal) }
                guard var r = raw else { continue }
                r["meal"] = .string(m.meal); r["id"] = .string(Ids.new())
                out.append(r)
            }
        }
        items = out
        loading = false
        original = [d.name, out] // (a name typed while it loaded is a change)
    }
    private func plan() async -> DayPlanResult? {
        await store.engineRef.dayFromItems(items, date: Day.today, target: target)
    }
    private func save() async {
        busy = true
        defer { busy = false }
        guard let p = await plan() else { return }
        SavedDays.add(SavedDay(id: day?.id ?? Ids.new(), name: String(named.prefix(40)), created: day?.created ?? Date(), plan: p), store)
        dismiss()
    }
    /// Which day it goes on (as planned food, ticked off as you eat), with the foods as they are here now.
    private func addToDiary() async {
        busy = true
        defer { busy = false }
        if let p = await plan() { adding = Adding(plan: p) }
    }
}
