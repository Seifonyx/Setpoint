import SwiftUI

/// One food category: your own foods, recipes, meals or favorites (same data as the web app's My foods page).
struct FoodLists: View {
    enum Kind: Hashable { case mine, recipes, meals, favorites }
    let kind: Kind
    @Environment(Store.self) private var store
    @State private var editing: EditFood?
    @State private var recipeEdit: EditFood?
    @State private var mealEdit: MealJob?
    struct MealJob: Identifiable { let id = UUID(); let meal: [String: JSONValue]? }
    @State private var favorites: [FoodHit] = []
    @State private var dupGroups = 0
    // the round + on a row: into the diary without leaving Foods
    @State private var logFood: LogJob?
    @State private var logMeal: LogJob?
    @State private var added: String?               // the day it went on, for the note
    struct LogJob: Identifiable { let id = UUID(); let ref: String; let name: String }

    private var title: LocalizedStringKey {
        switch kind { case .mine: "My foods"; case .recipes: "Recipes"; case .meals: "Meals"; case .favorites: "Favorites" }
    }

    struct EditFood: Identifiable { let id: String; let food: [String: JSONValue]? }

    private func list(_ key: String) -> [[String: JSONValue]] { (store.root[key]?.array ?? []).compactMap { $0.object } }
    private func remove(_ key: String, id: String) {
        store.setRoot(key, .array(list(key).filter { $0["id"]?.string != id }.map { .object($0) }))
    }

    var body: some View {
        Group {
            List {
                switch kind {
                case .mine:
                // only when there's something to merge, like Photos' Duplicates album
                if dupGroups > 0 {
                    Section {
                        NavigationLink { DuplicatesView() } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "square.on.square").font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(Brand.amber).frame(width: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Possible duplicates").font(.brand(.body, .semibold)).foregroundStyle(Brand.ink)
                                    Text(dupGroups == 1 ? LocalizedStringKey("1 food looks like it's saved twice") : "\(dupGroups) foods look like they're saved twice")
                                        .font(.brand(.footnote)).foregroundStyle(Brand.ink2)
                                }
                            }
                        }
                        .accessibilityIdentifier("dup-row")
                    }
                }
                Section {
                    let mine = list("myFoods")
                    if mine.isEmpty { Text("Foods you make show up here, like a protein shake or your mum's lasagna.").foregroundStyle(.secondary) }
                    ForEach(mine.indices, id: \.self) { i in
                        let f = mine[i]
                        HStack(spacing: 8) {
                            Button { editing = EditFood(id: f["id"]?.string ?? "", food: f) } label: {
                                HStack(spacing: 12) {
                                    FoodIcon(kind: "mine", size: 32)
                                    Text(f["name"]?.string ?? "").font(.brand(.body)).foregroundStyle(Brand.ink).lineLimit(2)
                                    Spacer(minLength: 8)
                                    Text(Fmt.kcal(f["kcal"]?.number ?? 0)).font(Brand.num(18, .semibold)).monospacedDigit().foregroundStyle(Brand.ink2)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            logButton(f, meal: false)
                        }
                        .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { remove("myFoods", id: f["id"]?.string ?? "") }.tint(Brand.danger) }
                    }
                } header: { Text("My foods") }

                case .recipes:
                let recipes = list("recipes")
                Section {
                    ForEach(recipes.indices, id: \.self) { i in
                        let r = recipes[i]
                        HStack(spacing: 8) {
                            Button { recipeEdit = EditFood(id: r["id"]?.string ?? "", food: r) } label: {
                                HStack(spacing: 12) {
                                    FoodIcon(kind: "recipe")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r["name"]?.string ?? "").foregroundStyle(Brand.ink).lineLimit(2)
                                        Text("\(Int(r["servings"]?.number ?? 1)) servings").font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
                                    }
                                    Spacer(minLength: 8)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            logButton(r, meal: false)
                        }
                        .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { remove("recipes", id: r["id"]?.string ?? "") }.tint(Brand.danger) }
                    }
                } header: { Text("Recipes") }

                case .meals:
                let meals = list("meals")
                if meals.isEmpty {
                    Section {
                        EmptyState(art: .plate, title: "No meals yet",
                                   message: "Build a meal from the foods you usually have together, then log it in one tap. Tap + to make one, or save one from the Diary (a meal's ⋯ › Save as meal).")
                    }
                }
                if !meals.isEmpty {
                    Section {
                        ForEach(meals.indices, id: \.self) { i in
                            let m = meals[i], items = (m["items"]?.array ?? []).compactMap { $0.object }
                            HStack(spacing: 8) {
                                Button { mealEdit = MealJob(meal: m) } label: {
                                    HStack(spacing: 12) {
                                        FoodIcon(kind: "meal")
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(m["name"]?.string ?? "").lineLimit(1)
                                            Text(items.compactMap { $0["name"]?.string }.joined(separator: ", ")).font(.brand(.subheadline)).foregroundStyle(Brand.ink2).lineLimit(1)
                                        }
                                        Spacer()
                                        Text(Fmt.kcal(items.reduce(0) { $0 + ($1["kcal"]?.number ?? 0) })).font(Brand.num(18, .semibold)).monospacedDigit().foregroundStyle(Brand.ink2)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                logButton(m, meal: true)
                            }
                            .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { remove("meals", id: m["id"]?.string ?? "") }.tint(Brand.danger) }
                        }
                    }
                }

                case .favorites:
                if favorites.isEmpty { Text("Tap the star on any food to keep it here.").foregroundStyle(.secondary) }
                if !favorites.isEmpty {
                    Section("Favorites") {
                        ForEach(favorites) { f in
                            LabeledContent { Text(f.sub ?? "").font(.brand(.subheadline)).foregroundStyle(.secondary) } label: { Text(f.name) }
                                .swipeActions {
                                    Button("Remove", systemImage: "star.slash", role: .destructive) {
                                        store.setRoot("favs", .array((store.root["favs"]?.array ?? []).filter { $0.string != f.id }))
                                    }.tint(Brand.danger)
                                }
                        }
                    }
                }
                }
            }
            .brandList()
            .navigationTitle(title)
            .toolbar {
                // a + up top for making a new one
                if kind != .favorites {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(kind == .mine ? "New food" : kind == .recipes ? "New recipe" : "New meal", systemImage: "plus") {
                            switch kind {
                            case .mine: editing = EditFood(id: "new", food: nil)
                            case .recipes: recipeEdit = EditFood(id: "new", food: nil)
                            default: mealEdit = MealJob(meal: nil)
                            }
                        }
                        .buttonStyle(.glassProminent).tint(Brand.green)
                    }
                }
            }
            .taskWhenShown(.foods, id: "\(store.version)|\(store.foodsReady)") {
                if kind == .mine { dupGroups = await store.engineRef.dupGroups().count }
                if kind == .favorites { favorites = await store.engineRef.list("favorites", meal: "snacks") }
            }
            .sheet(item: $editing) { e in CustomFoodSheet(food: e.food) }
            .sheet(item: $logFood) { j in LogFoodSheet(foodID: j.ref) { showAdded(Day.today) } }
            .sheet(item: $logMeal) { j in LogMealSheet(mealID: j.ref, name: j.name) { showAdded($0) } }
            .modifier(AddedNote(text: added.map(addedText)))
            .sheet(item: $recipeEdit) { e in RecipeEditor(recipe: e.food) }
            .task { // build-server screenshots: -open recipe opens the first recipe
                if kind == .recipes, UserDefaults.standard.string(forKey: "open") == "recipe", let r = list("recipes").first { recipeEdit = EditFood(id: r["id"]?.string ?? "", food: r) }
            }
            .sheet(item: $mealEdit) { j in MealEditor(meal: j.meal) }
        }
    }

    /// The round + that puts it in your diary (a food or recipe: its amount first; a meal: which meal and day).
    private func logButton(_ x: [String: JSONValue], meal: Bool) -> some View {
        let job = LogJob(ref: x["id"]?.string ?? "", name: x["name"]?.string ?? "")
        return AddRowButton(Text("Log \(job.name)")) { if meal { logMeal = job } else { logFood = job } }
            .accessibilityIdentifier("log-row")
    }
    private func showAdded(_ day: String) {
        Task {
            try? await Task.sleep(for: .milliseconds(350)) // once the sheet has gone
            added = day
            try? await Task.sleep(for: .seconds(ProcessInfo.processInfo.arguments.contains("-uitest") ? 8 : 2))
            added = nil
        }
    }
}

/// Make or change one of your own foods (per serving, like a nutrition label).
struct CustomFoodSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let food: [String: JSONValue]?
    var prefill: String = ""
    /// Numbers read from a nutrition label (per serving), for you to check.
    var values: LabelReader.Values? = nil
    @State private var name = ""
    @State private var unit = ""
    @State private var grams = ""
    @State private var kcal = ""
    @State private var p = ""
    @State private var c = ""
    @State private var f = ""
    @State private var nuts: [String: String] = [:]   // every other nutrient, per serving
    @State private var error: String?

    /// All the nutrients you can add, grouped like a full nutrition label.
    static var groups: [(LocalizedStringKey, [(String, LocalizedStringKey, String)])] { [
        ("Fats", [("sat", "Saturated fat", "g"), ("trans", "Trans fat", "g"), ("mono", "Monounsaturated fat", "g"), ("poly", "Polyunsaturated fat", "g"),
                  ("chol", "Cholesterol", "mg"), ("ala", "Omega-3 (ALA)", "g"), ("epa", "Omega-3 (EPA)", "g"), ("dha", "Omega-3 (DHA)", "g"), ("la", "Omega-6", "g")]),
        ("Carbs", [("fib", "Fiber", "g"), ("sug", "Sugars", "g")]),
        ("Minerals", [("na", "Sodium", "mg"), ("k", "Potassium", "mg"), ("ca", "Calcium", "mg"), ("fe", "Iron", "mg"), ("mg", "Magnesium", "mg"),
                      ("zn", "Zinc", "mg"), ("ph", "Phosphorus", "mg"), ("cu", "Copper", "mg"), ("mn", "Manganese", "mg"), ("se", "Selenium", "µg")]),
        ("Vitamins", [("vA", "Vitamin A", "µg"), ("vC", "Vitamin C", "mg"), ("vD", "Vitamin D", "µg"), ("vE", "Vitamin E", "mg"), ("vK", "Vitamin K", "µg"),
                      ("b1", "Thiamin (B1)", "mg"), ("b2", "Riboflavin (B2)", "mg"), ("b3", "Niacin (B3)", "mg"), ("b5", "Pantothenic acid (B5)", "mg"),
                      ("b6", "Vitamin B6", "mg"), ("fol", "Folate", "µg"), ("b12", "Vitamin B12", "µg"), ("chl", "Choline", "mg")]),
        ("Other", [("water", "Water", "g"), ("caff", "Caffeine", "mg"), ("alc", "Alcohol", "g")]),
    ] }

    private func num(_ s: String) -> Double? { s.isEmpty ? nil : Double(s.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "٫", with: ".")) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WordsField(label: "Name", text: $name, placeholder: "e.g. Protein shake")
                } header: { Text("Food") }
                Section {
                    WordsField(label: "Serving name", text: $unit, placeholder: "e.g. scoop, slice, bowl")
                    NumberField(label: "Weight of one serving", text: $grams, unit: "g", placeholder: "–")
                } header: { Text("Serving") } footer: { Text("Add the weight if you'd like to log it in grams too.") }
                Section {
                    NumberField(label: "Calories", text: $kcal, unit: "kcal", big: true)
                    NumberField(label: "Protein", text: $p, unit: "g")
                    NumberField(label: "Carbs", text: $c, unit: "g")
                    NumberField(label: "Fat", text: $f, unit: "g")
                } header: { Text("Nutrition facts") } footer: {
                    if let error { Text(error).foregroundStyle(Brand.danger) }
                    else if let k = estimate { Text("Per serving. About \(Fmt.kcal(k)) kcal from the macros.") }
                    else { Text("Per serving, as on the label.") }
                }
                // everything else on the label: each group folds, so the form stays short until you need it
                ForEach(Self.groups.indices, id: \.self) { gi in
                    let g = Self.groups[gi]
                    Section {
                        DisclosureGroup {
                            ForEach(g.1, id: \.0) { n in
                                NumberField(label: n.1, text: Binding(get: { nuts[n.0] ?? "" }, set: { nuts[n.0] = $0 }), unit: LocalizedStringKey(n.2), placeholder: "–")
                            }
                        } label: {
                            HStack {
                                Text(g.0).font(.brand(.body, .semibold))
                                Spacer()
                                let filled = g.1.filter { !(nuts[$0.0] ?? "").isEmpty }.count
                                if filled > 0 { Text("\(filled)").font(.brand(.caption, .semibold)).foregroundStyle(Brand.ink2).monospacedDigit() }
                            }
                        }
                        .tint(Brand.ink2)
                    } header: { if gi == 0 { Text("More nutrition facts") } }
                }
            }
            .brandList()
            .navigationTitle(food == nil ? "New food" : "Edit food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).buttonStyle(.glassProminent).tint(Brand.green) }
            }
            .onAppear {
                guard let x = food else {
                    if name.isEmpty { name = prefill }
                    if let v = values {
                        func t(_ d: Double?) -> String { d.map { $0.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) } ?? "" }
                        kcal = t(v.kcal); p = t(v.protein); c = t(v.carbs); f = t(v.fat); grams = t(v.grams)
                    }
                    return
                }
                name = x["name"]?.string ?? ""; unit = x["unit"]?.string ?? ""
                grams = x["g"]?.number.map { $0.formatted(.number.grouping(.never)) } ?? ""
                kcal = x["kcal"]?.number.map { String(Int($0)) } ?? ""
                p = x["p"]?.number.map { $0.formatted(.number.grouping(.never)) } ?? ""
                c = x["c"]?.number.map { $0.formatted(.number.grouping(.never)) } ?? ""
                f = x["f"]?.number.map { $0.formatted(.number.grouping(.never)) } ?? ""
                for (k, v) in x["n"]?.object ?? [:] { if let d = v.number { nuts[k] = d.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) } }
            }
        }
    }
    private var estimate: Double? {
        let pp = num(p) ?? 0, cc = num(c) ?? 0, ff = num(f) ?? 0
        return pp + cc + ff > 0 ? 4 * pp + 4 * cc + 9 * ff : nil
    }
    private func row(_ title: LocalizedStringKey, _ text: Binding<String>, _ unit: LocalizedStringKey) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("0", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }
    private func save() {
        let nm = name.trimmingCharacters(in: .whitespaces)
        guard !nm.isEmpty else { error = String(localized: "Give it a name"); return }
        guard let k = num(kcal) ?? estimate, (0...10000).contains(k) else { error = String(localized: "Enter the calories per serving"); return }
        if !grams.isEmpty, (num(grams) ?? 0) <= 0 { error = String(localized: "Check the weight"); return }
        var v: [String: JSONValue] = food ?? ["id": .string("c" + Ids.new())]
        v["name"] = .string(String(nm.prefix(60)))
        v["unit"] = .string(String((unit.trimmingCharacters(in: .whitespaces).isEmpty ? "serving" : unit).prefix(30)))
        v["g"] = num(grams).map { .number(($0 * 10).rounded() / 10) } ?? .null
        v["kcal"] = .number(k.rounded())
        v["p"] = .number(num(p) ?? 0); v["c"] = .number(num(c) ?? 0); v["f"] = .number(num(f) ?? 0)
        var n: [String: JSONValue] = [:]
        for (k, t) in nuts { if let d = num(t), d >= 0 { n[k] = .number(d) } }
        v["n"] = .object(n)
        var all = (store.root["myFoods"]?.array ?? []).compactMap { $0.object }
        if let i = all.firstIndex(where: { $0["id"]?.string == v["id"]?.string }) { all[i] = v } else { all.append(v) }
        store.setRoot("myFoods", .array(all.map { .object($0) }))
        dismiss()
    }
}

/// Where a Foods card goes.
enum FoodsRoute: Hashable { case list(FoodLists.Kind), savedDays }

/// Foods: what you keep (your own foods, recipes, meals and saved days) as cards that say what each is for, how many
/// you have, and a button to make one; then, smaller, what Setpoint does for you with them (Repeating, Plan my day).
struct FoodsView: View {
    @Environment(Store.self) private var store
    @State private var openPlanner = false
    @State private var openRepeating = false
    @State private var newFood = false
    @State private var newRecipe = false
    @State private var newMeal = false
    @State private var newDay = false
    @State private var openSaved = false            // build-server screenshots
    @State private var importing = UserDefaults.standard.string(forKey: "open") == "importrecipe" // build-server screenshots
    @State private var imported: Imported?
    struct Imported: Identifiable { let id = UUID(); let recipe: [String: JSONValue] }
    @State private var shotList: FoodLists.Kind?   // build-server screenshots
    @State private var openDups = false            // build-server screenshots
    private func count(_ k: String) -> Int { store.root[k]?.array?.count ?? 0 }
    private var repeating: [[String: JSONValue]] {
        (store.root["repeats"]?.array ?? []).compactMap { $0.object }.filter { $0["paused"]?.bool != true }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    card(.list(.mine), FoodType.mine.icon, FoodType.mine.color, "My foods",
                         "Anything that isn't in the database, with its own serving and nutrition label.",
                         count("myFoods"), make: "New food") { newFood = true }
                    card(.list(.recipes), FoodType.recipe.icon, FoodType.recipe.color, "Recipes",
                         "Cook once, log a serving: every ingredient is added up for you.",
                         count("recipes"), make: "New recipe", also: ("Import", "square.and.arrow.down", { importing = true })) { newRecipe = true }
                    card(.list(.meals), FoodType.meal.icon, FoodType.meal.color, "Meals",
                         "Foods you often have together, logged in one tap.",
                         count("meals"), make: "New meal") { newMeal = true }
                    card(.savedDays, "calendar.badge.checkmark", Brand.amber, "Saved days",
                         "A whole day of food, kept to log again in one go. Build one here, or save one from Plan my day.",
                         store.ios("savedDays")?.array?.count ?? 0, make: "New day") { newDay = true }
                    tools
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .tabRoot(.foods) // tapping Foods again comes back here
            .paperPage()
            .shrinksTabBar()
            .navigationTitle("Foods")
            .navigationDestination(for: FoodsRoute.self) { r in
                switch r {
                case .list(let k): FoodLists(kind: k)
                case .savedDays: SavedDaysView()
                }
            }
            .navigationDestination(isPresented: $openPlanner) { DayPlannerView() }
            .navigationDestination(isPresented: $openRepeating) { RepeatingView() }
            .navigationDestination(item: $shotList) { FoodLists(kind: $0) }
            .navigationDestination(isPresented: $openDups) { DuplicatesView() }
            .navigationDestination(isPresented: $openSaved) { SavedDaysView() }
            .sheet(isPresented: $newFood) { CustomFoodSheet(food: nil) }
            .sheet(isPresented: $newRecipe) { RecipeEditor(recipe: nil) }
            // imported: the import sheet closes, then the recipe opens in the editor to save
            .sheet(isPresented: $importing) {
                ImportRecipeSheet { r in Task { try? await Task.sleep(for: .milliseconds(450)); imported = Imported(recipe: r) } }
            }
            .sheet(item: $imported) { RecipeEditor(recipe: $0.recipe) }
            .sheet(isPresented: $newMeal) { MealEditor(meal: nil) }
            .sheet(isPresented: $newDay) { DayEditor(day: nil) }
            .task { // build-server screenshots: -open planner / repeating / recipe / mine / dups / newfood / newmeal / newday / saveddays
                SavedDays.moveOld(store)
                let o = UserDefaults.standard.string(forKey: "open")
                openPlanner = o == "planner"; openRepeating = o == "repeating"
                shotList = o == "recipe" ? .recipes : o == "mine" ? .mine : nil
                newFood = o == "newfood"; newMeal = o == "newmeal"; newDay = o == "newday"; openDups = o == "dups"; openSaved = o == "saveddays"
            }
        }
    }

    /// One of your own lists: tap the card to open it, or the button to make a new one straight away.
    private func card(_ route: FoodsRoute, _ icon: String, _ color: Color, _ title: LocalizedStringKey, _ about: LocalizedStringKey,
                      _ n: Int, make: LocalizedStringKey, also: (LocalizedStringKey, String, () -> Void)? = nil,
                      _ action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: route) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(color)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(title).font(Brand.display(20, .bold)).foregroundStyle(Brand.ink)
                            if n > 0 { Text("\(n)").font(Brand.num(18, .semibold)).monospacedDigit().foregroundStyle(Brand.ink2) }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.forward").font(.brand(.footnote, .bold)).foregroundStyle(Brand.ink2)
                        }
                        Text(about).font(.brand(.subheadline)).foregroundStyle(Brand.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                Button(action: action) {
                    // one colour for every New button: the app's action green (the icons carry each type's colour)
                    Label(make, systemImage: "plus").font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.green)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(Brand.greenSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                if let also {
                    // a second way in (Import a recipe): the same shape, quieter
                    Button(action: also.2) {
                        Label(also.0, systemImage: also.1).font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.ink)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .overlay(Capsule().strokeBorder(Brand.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("import-recipe")
                }
            }
            .padding(.leading, 42)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .brandCard()
    }

    /// What Setpoint does for you with your foods: two tiles side by side, under the cards for what you keep.
    private var tools: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Done for you").font(Brand.display(17, .bold)).foregroundStyle(Brand.ink2)
                .padding(.leading, 4).padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 12) {
                NavigationLink { RepeatingView() } label: {
                    let n = repeating.count
                    tile("Repeating", "repeat", Brand.blue,
                         n > 0 ? LocalizedStringKey("\(n) foods on repeat") : "Logged for you on the days you pick")
                }
                .accessibilityIdentifier("tile-repeating")
                NavigationLink { DayPlannerView() } label: {
                    tile("Plan my day", "calendar.day.timeline.left", Brand.green, "A balanced day for your targets")
                }
                .accessibilityIdentifier("tile-planner")
            }
            .buttonStyle(.plain)
        }
    }

    /// One tile: its icon in a soft round badge, then its name and what it's doing now.
    private func tile(_ title: LocalizedStringKey, _ icon: String, _ color: Color, _ status: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(color)
                    .frame(width: 40, height: 40)
                    .background(color.opacity(0.14), in: Circle())
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward").font(.brand(.footnote, .bold)).foregroundStyle(Brand.ink2)
                    .padding(.top, 4)
            }
            Spacer(minLength: 18)
            Text(title).font(Brand.display(18, .bold)).foregroundStyle(Brand.ink).lineLimit(1).minimumScaleFactor(0.85)
            Text(status).font(.brand(.footnote)).foregroundStyle(Brand.ink2)
                .lineLimit(2, reservesSpace: true).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .brandCard(padding: 16)
        .contentShape(.rect)
    }
}
