import SwiftUI

/// What you changed: one of your foods, a recipe or a meal, with its name before (items still called that follow a
/// rename) and, for a meal, its foods before (to tell how many servings each logged copy of it was).
struct UseChange: Sendable {
    enum Kind: Sendable { case food, recipe, meal }
    let kind: Kind
    let id: String
    let name: String
    var oldName: String
    var oldItems: [[String: JSONValue]] = []
    /// Calories before and after (a serving of your food, a whole meal), shown at the top when they moved.
    var before: Double? = nil
    var after: Double? = nil
}

/// Everywhere it's used with the old numbers, each already redone, waiting for your yes.
struct UsePlan: Identifiable {
    let id = UUID()
    let change: UseChange
    var meals: [JSONValue]? = nil        // the whole meals list, redone
    var mealNames: [String] = []
    var repeats: [JSONValue]? = nil      // the whole repeats list, redone
    var repeatNames: [String] = []
    var days: [JSONValue]? = nil         // the whole saved days list, redone
    var dayNames: [String] = []
    var ahead: [String: [String: [String: JSONValue]]] = [:]   // today and days to come: day → food id → redone
    var earlier: [String: [String: [String: JSONValue]]] = [:] // days before today
    var recipes: [String] = []           // recipes with it in: they always use it as it is now
    static func count(_ d: [String: [String: [String: JSONValue]]]) -> Int { d.values.reduce(0) { $0 + $1.count } }
    var isEmpty: Bool { mealNames.isEmpty && repeatNames.isEmpty && dayNames.isEmpty && ahead.isEmpty && earlier.isEmpty }
}

/// Finding where a food, recipe or meal you changed is used (your diary, meals, repeats and saved days), and carrying
/// the change there.
@MainActor
enum Uses {
    static func find(_ c: UseChange, _ store: Store) async -> UsePlan {
        var plan = UsePlan(change: c)
        let eng = store.engineRef // the change itself is handed to the engine first
        let today = Day.today
        let names: [String: (String, String)] = c.kind != .meal && c.oldName != c.name ? [c.id: (c.oldName, c.name)] : [:]
        // recipes with your food in: they work their numbers out from it each time, so they follow by themselves, but
        // a serving of one already logged keeps the numbers it had
        let recipes = c.kind == .food ? (store.root["recipes"]?.array ?? []).compactMap(\.object)
            .filter { ($0["items"]?.array ?? []).contains { $0["ref"]?.string == c.id } } : []
        plan.recipes = recipes.compactMap { $0["name"]?.string }
        let refs = Set([c.id] + recipes.compactMap { $0["id"]?.string })
        func uses(_ it: [String: JSONValue]) -> Bool {
            if c.kind == .meal { return it["mid"]?.string == c.id }
            if let r = it["ref"]?.string, refs.contains(r) { return true }
            if (it["rc"]?["items"]?.array ?? []).contains(where: { $0["ref"]?.string == c.id }) { return true }
            return (it["mi"]?.array ?? []).contains { $0.object.map(uses) ?? false }
        }
        // A meal logged as one entry, made again from the meal as it is now, at the same number of servings.
        let oldTotal = c.oldItems.reduce(0) { $0 + ($1["kcal"]?.number ?? 0) }
        func mealAgain(_ it: [String: JSONValue]) async -> (changed: Bool, item: [String: JSONValue]) {
            let had = (it["mi"]?.array ?? []).reduce(0) { $0 + ($1["kcal"]?.number ?? 0) }
            let k = oldTotal > 0 && had > 0 ? max(0.5, (had / oldTotal * 2).rounded() / 2) : 1
            guard let fresh = await eng.logMeal(c.id, meal: it["meal"]?.string ?? "snacks", factor: k, separate: false).first else { return (changed: false, item: it) }
            var n = it
            for key in ["mi", "kcal", "protein", "carbs", "fat"] { n[key] = fresh[key] }
            if it["name"]?.string == c.oldName { n["name"] = .string(c.name) }
            return (changed: n != it, item: n)
        }
        func redo(_ items: [[String: JSONValue]]) async -> [(changed: Bool, item: [String: JSONValue])] {
            guard !items.isEmpty else { return [] }
            if c.kind == .meal {
                var out: [(changed: Bool, item: [String: JSONValue])] = []
                for it in items {
                    if uses(it) { out.append(await mealAgain(it)) } else { out.append((changed: false, item: it)) }
                }
                return out
            }
            let r = await eng.refreshItems(items, ids: [c.id], names: names)
            guard r.count == items.count else { return items.map { (changed: false, item: $0) } }
            return zip(r, items).map { pair in (changed: pair.0.changed, item: pair.0.item.object ?? pair.1) }
        }

        // the diary, every day
        var flat: [[String: JSONValue]] = [], at: [(day: String, id: String)] = []
        for (day, list) in store.food { for f in list where uses(f.raw) { flat.append(f.raw); at.append((day, f.id)) } }
        for (i, r) in await redo(flat).enumerated() where r.changed {
            let w = at[i]
            if w.day >= today { plan.ahead[w.day, default: [:]][w.id] = r.item } else { plan.earlier[w.day, default: [:]][w.id] = r.item }
        }

        // meals with the food or recipe in
        if c.kind != .meal {
            var meals = (store.root["meals"]?.array ?? []).compactMap(\.object)
            for i in meals.indices {
                let items = (meals[i]["items"]?.array ?? []).compactMap(\.object)
                guard items.contains(where: uses) else { continue }
                let done = await redo(items)
                guard done.contains(where: { $0.changed }) else { continue }
                meals[i]["items"] = .array(done.map { .object($0.item) })
                plan.mealNames.append(meals[i]["name"]?.string ?? "")
            }
            if !plan.mealNames.isEmpty { plan.meals = meals.map { .object($0) } }
        }

        // foods on repeat
        var reps = (store.root["repeats"]?.array ?? []).compactMap(\.object)
        for i in reps.indices {
            guard let it = reps[i]["item"]?.object, uses(it), let r = await redo([it]).first, r.changed else { continue }
            reps[i]["item"] = .object(r.item); reps[i]["u"] = .number(Store.nowMs)
            plan.repeatNames.append(r.item["name"]?.string ?? "")
        }
        if !plan.repeatNames.isEmpty { plan.repeats = reps.map { .object($0) } }

        // saved days: their foods as logged (a planned one as it was planned), redone, then the day made again
        var list = store.ios("savedDays")?.array ?? []
        for d in SavedDays.load(store) {
            var raws: [[String: JSONValue]] = []
            for m in d.plan.meals where m.on {
                for it in m.items {
                    var r = it.raw?.object ?? ["ref": .string(it.ref), "name": .string(it.name), "qty": .number(it.qty), "unit": .string(it.unit),
                                               "g": .number(it.g), "kcal": .number(it.kcal), "protein": .number(it.protein),
                                               "carbs": .number(it.carbs), "fat": .number(it.fat)]
                    r["meal"] = .string(m.meal); r["id"] = .string(Ids.new())
                    raws.append(r)
                }
            }
            guard raws.contains(where: uses) else { continue }
            let done = await redo(raws)
            guard done.contains(where: { $0.changed }),
                  let p = await eng.dayFromItems(done.map { $0.item }, date: today, target: store.plans[today] ?? store.plan(today)),
                  let data = try? JSONEncoder().encode(SavedDay(id: d.id, name: d.name, created: d.created, plan: p, u: Store.nowMs)),
                  let v = try? JSONDecoder().decode(JSONValue.self, from: data),
                  let i = list.firstIndex(where: { $0["id"]?.string == d.id }) else { continue }
            list[i] = v
            plan.dayNames.append(d.name)
        }
        if !plan.dayNames.isEmpty { plan.days = list }
        return plan
    }

    static func apply(_ p: UsePlan, meals: Bool, repeats: Bool, days: Bool, ahead: Bool, earlier: Bool, _ store: Store) {
        var food: [String: [String: [String: JSONValue]]] = [:]
        if ahead { food.merge(p.ahead) { a, _ in a } }
        if earlier { food.merge(p.earlier) { a, _ in a } }
        let list = { (on: Bool, v: [JSONValue]?) -> JSONValue? in on ? v.map { JSONValue.array($0) } : nil }
        store.applyUses(food: food, meals: list(meals, p.meals), repeats: list(repeats, p.repeats), savedDays: list(days, p.days),
                        label: String(localized: "Updated where \(p.change.name) is used"))
    }
}

/// After you change one of your foods, a recipe or a meal: where it's still used with its old numbers, how many of
/// each, and a yes or no for each place. Today and days ahead, meals, saved days and repeats start on; earlier days
/// start off (they're what you ate then).
struct UpdateUsesSheet: View {
    let plan: UsePlan
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var ahead = true
    @State private var earlier = false
    @State private var meals = true
    @State private var days = true
    @State private var repeats = true

    private var type: FoodType {
        switch plan.change.kind { case .food: .mine; case .recipe: .recipe; case .meal: .meal }
    }
    private var aheadN: Int { UsePlan.count(plan.ahead) }
    private var earlierN: Int { UsePlan.count(plan.earlier) }
    private var chosen: Int {
        (ahead ? aheadN : 0) + (earlier ? earlierN : 0) + (meals ? plan.mealNames.count : 0)
            + (days ? plan.dayNames.count : 0) + (repeats ? plan.repeatNames.count : 0)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                VStack(spacing: 0) {
                    let rows = places
                    ForEach(rows.indices, id: \.self) { i in
                        rows[i]
                        if i < rows.count - 1 { Divider().overlay(Brand.line).padding(.leading, 64) }
                    }
                }
                .brandCard(padding: 0)
                if earlier && earlierN > 0 {
                    Label("Earlier days' totals change with them.", systemImage: "info.circle")
                        .font(.brand(.footnote)).foregroundStyle(Brand.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 16)
            .animation(.snappy, value: earlier)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { buttons }
        .background(Brand.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Brand.bg)
        .sensoryFeedback(.selection, trigger: chosen)
    }

    /// The thing you changed, in its own colour, with a small green "update" mark; the question; and its calories
    /// before and after when they moved.
    private var header: some View {
        VStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: type.icon)
                    .font(.system(size: 28, weight: .semibold)).foregroundStyle(type.color)
                    .frame(width: 72, height: 72)
                    .background(type.color.opacity(0.14), in: Circle())
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(Brand.onGreen)
                    .frame(width: 26, height: 26)
                    .background(Brand.green, in: Circle())
                    .overlay(Circle().strokeBorder(Brand.bg, lineWidth: 3))
                    .offset(x: 2, y: 2)
            }
            .accessibilityHidden(true)
            Text("Update where it's used?")
                .font(Brand.display(24, .bold)).foregroundStyle(Brand.ink)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("uses-title")
            Text("\(plan.change.name) has changed. Here's where it's still used as it was.")
                .font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let b = plan.change.before, let a = plan.change.after, b.rounded() != a.rounded() {
                HStack(spacing: 8) {
                    Text(Fmt.kcal(b)).strikethrough(color: Brand.ink2).foregroundStyle(Brand.ink2)
                    Image(systemName: "arrow.forward").font(.system(size: 12, weight: .bold)).foregroundStyle(Brand.ink2)
                        .flipsForRightToLeftLayoutDirection(true)
                    Text("\(Fmt.kcal(a)) kcal").foregroundStyle(Brand.ink)
                }
                .font(Brand.num(18, .semibold)).monospacedDigit()
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(Brand.card2, in: Capsule())
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// One row for each kind of place it's in.
    private var places: [AnyView] {
        var out: [AnyView] = []
        if aheadN > 0 {
            out.append(AnyView(row("ahead", "book.pages.fill", Brand.green, "Today and days ahead", String(localized: "In your diary"), aheadN, $ahead)))
        }
        if earlierN > 0, let first = plan.earlier.keys.min() {
            let since = Day.date(first).formatted(.dateTime.day().month(.abbreviated))
            out.append(AnyView(row("earlier", "clock.arrow.circlepath", Brand.amber, "Earlier days", String(localized: "Since \(since)"), earlierN, $earlier)))
        }
        if !plan.mealNames.isEmpty {
            out.append(AnyView(row("meals", FoodType.meal.icon, FoodType.meal.color, "Meals", plan.mealNames.joined(separator: ", "), plan.mealNames.count, $meals)))
        }
        if !plan.dayNames.isEmpty {
            out.append(AnyView(row("days", "calendar.badge.checkmark", Brand.amber, "Saved days", plan.dayNames.joined(separator: ", "), plan.dayNames.count, $days)))
        }
        if !plan.repeatNames.isEmpty {
            out.append(AnyView(row("repeats", "repeat", Brand.blue, "Repeating", plan.repeatNames.joined(separator: ", "), plan.repeatNames.count, $repeats)))
        }
        if !plan.recipes.isEmpty {
            // recipes need no yes: they always work their numbers out from your food as it is now
            out.append(AnyView(
                HStack(spacing: 12) {
                    badge(FoodType.recipe.icon, FoodType.recipe.color)
                    VStack(alignment: .leading, spacing: 2) {
                        title("Recipes", plan.recipes.count, FoodType.recipe.color)
                        Text("Always up to date").font(.brand(.footnote)).foregroundStyle(Brand.ink2).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Brand.green)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("uses-recipes")
            ))
        }
        return out
    }

    private func row(_ id: String, _ icon: String, _ color: Color, _ name: LocalizedStringKey, _ detail: String, _ n: Int,
                     _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on.animation(.snappy)) {
            HStack(spacing: 12) {
                badge(icon, color)
                    .opacity(on.wrappedValue ? 1 : 0.45)
                VStack(alignment: .leading, spacing: 2) {
                    title(name, n, color)
                    Text(detail).font(.brand(.footnote)).foregroundStyle(Brand.ink2).lineLimit(1)
                }
            }
        }
        .tint(Brand.green)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityIdentifier("uses-\(id)")
    }
    private func badge(_ icon: String, _ color: Color) -> some View {
        Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(color.opacity(0.14), in: Circle())
    }
    private func title(_ name: LocalizedStringKey, _ n: Int, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(name).font(.brand(.body, .semibold)).foregroundStyle(Brand.ink)
            Text(n.formatted()).font(Brand.num(18, .semibold)).monospacedDigit().foregroundStyle(color)
        }
    }

    private var buttons: some View {
        VStack(spacing: 4) {
            Button {
                Uses.apply(plan, meals: meals, repeats: repeats, days: days, ahead: ahead, earlier: earlier, store)
                dismiss()
            } label: {
                HStack(spacing: 8) {
                    Text("Update")
                    Text(chosen.formatted()).font(Brand.num(17, .semibold)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 1)
                        .background(Brand.onGreen.opacity(0.22), in: Capsule())
                        .contentTransition(.numericText())
                        .animation(.snappy, value: chosen)
                }
                .font(.brand(.headline))
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.glassProminent).tint(Brand.green)
            .disabled(chosen == 0)
            .accessibilityIdentifier("uses-update")
            Button { dismiss() } label: {
                Text("Keep them as they are").font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.ink2)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("uses-keep")
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 6)
    }
}
