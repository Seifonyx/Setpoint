import Foundation
import JavaScriptCore

/// Setpoint's food search and maths (engine/src), run in JavaScriptCore (built by engine/build.js). The screens are
/// native SwiftUI; all search results, amounts, targets and expenditure come from this one place.
/// An actor, so it works off the main thread and one thing at a time.
actor Engine {
    static let shared = Engine()
    private let ctx: JSContext
    private let sp: JSValue
    private var stateVersion = -1
    private(set) var foodsReady = false

    init() {
        let c = JSContext()!
        c.exceptionHandler = { _, e in print("Engine error:", e?.toString() ?? "?") }
        if let u = Bundle.main.url(forResource: "engine", withExtension: "js"), let s = try? String(contentsOf: u, encoding: .utf8) {
            c.evaluateScript(s)
        }
        ctx = c
        sp = c.objectForKeyedSubscript("SP")
        // Food names, units and plan messages come out in Arabic when the app runs in Arabic (the web app's ar.js).
        sp.invokeMethod("setLang", withArguments: [Bundle.main.preferredLocalizations.first?.hasPrefix("ar") == true ? "ar" : "en"])
    }

    /// Your latest data, handed over by the app without waiting (stage): taken in before the engine's next job, so the
    /// engine never works on, or hands back, an older copy than the app has.
    nonisolated let staged = Staged()
    final class Staged: @unchecked Sendable {
        private let lock = NSLock()
        private var value: (json: EncodedData, version: Int)?
        func put(_ json: EncodedData, _ version: Int) { lock.lock(); value = (json, version); lock.unlock() }
        func take() -> (json: EncodedData, version: Int)? { lock.lock(); defer { value = nil; lock.unlock() }; return value }
    }
    nonisolated func stage(_ json: EncodedData, version: Int) { staged.put(json, version) }
    private func takeStaged() {
        // written out as text here, off the main thread (unless the save file already did it)
        guard let s = staged.take(), s.version > stateVersion, let data = s.json.data else { return }
        stateVersion = s.version
        _ = sp.invokeMethod("setState", withArguments: [String(decoding: data, as: UTF8.self)])
    }
    /// Takes in staged data now (call() does this before every job anyway).
    func applyStaged() { takeStaged() }

    private func call(_ fn: String, _ args: [Any] = []) -> String? {
        takeStaged()
        guard let r = sp.invokeMethod(fn, withArguments: args), !r.isUndefined, !r.isNull else { return nil }
        let s = r.toString() ?? ""
        return s == "null" ? nil : s
    }
    private func decode<T: Decodable>(_ type: T.Type, _ fn: String, _ args: [Any] = []) -> T? {
        guard let s = call(fn, args), let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    /// An answer kept as it is (a food, part of your data), read straight from its text.
    private func json(_ fn: String, _ args: [Any] = []) -> JSONValue? { call(fn, args).flatMap { JSONValue.parse($0) } }

    // MARK: Data

    /// Hands the engine your data. Older versions arriving late are ignored.
    func setState(_ json: String, version: Int) {
        takeStaged()
        guard version > stateVersion else { return }
        stateVersion = version
        _ = call("setState", [json])
    }
    /// The engine's copy of your data, read here (off the main thread: it's all of it).
    func state() -> [String: JSONValue]? { json("getState")?.object }
    /// Reads JSON text off the main thread.
    func read(_ text: String) -> [String: JSONValue]? { JSONValue.parse(text)?.object }
    func part(_ key: String) -> JSONValue? { json("part", [key]) }

    func loadFoods() {
        guard !foodsReady, let u = Bundle.main.url(forResource: "foods", withExtension: "json"), let s = try? String(contentsOf: u, encoding: .utf8) else { return }
        _ = call("loadFoods", [s])
        foodsReady = sp.forProperty("ready").toBool()
    }

    // MARK: Adding food

    func search(_ q: String, meal: String) -> [FoodHit] { decode([FoodHit].self, "search", [q, meal]) ?? [] }
    func search(_ q: String, meal: String, sort: String, verifiedOnly: Bool) -> [FoodHit] { decode([FoodHit].self, "searchSorted", [q, meal, sort, verifiedOnly]) ?? [] }
    func list(_ kind: String, meal: String) -> [FoodHit] { decode([FoodHit].self, kind, [meal]) ?? [] }
    func list(_ kind: String, meal: String, sort: String, verifiedOnly: Bool) -> [FoodHit] { decode([FoodHit].self, "listSorted", [kind, meal, sort, verifiedOnly]) ?? [] }
    /// Search inside Favorites ("favorites") or My foods ("mine") only, in that tab's sort order.
    func searchIn(_ q: String, meal: String, kind: String, sort: String, verifiedOnly: Bool) -> [FoodHit] {
        decode([FoodHit].self, "searchIn", [q, meal, kind, sort, verifiedOnly]) ?? []
    }
    /// Recent ("recent") or most-logged ("frequent") foods at one meal.
    func mealList(_ meal: String, sort: String) -> [FoodHit] { decode([FoodHit].self, "mealList", [meal, sort]) ?? [] }
    /// A recipe page's own recipe (name, servings, ingredient lines), or nil if the page doesn't describe one.
    func recipe(fromHTML html: String) -> PageRecipe? { decode(PageRecipe.self, "recipeFromHtml", [html]) }
    /// Ingredient lines ("1 ½ cups rice") matched to foods, with amounts.
    func importLines(_ lines: [String]) -> [ImportedLine] {
        guard let d = try? JSONEncoder().encode(lines), let t = String(data: d, encoding: .utf8) else { return [] }
        return decode([ImportedLine].self, "importLines", [t]) ?? []
    }
    /// My foods as one list: your own foods, recipes and saved meals together, in one sort order.
    func mineAll(meal: String, sort: String) -> [FoodHit] { decode([FoodHit].self, "mineAll", [meal, sort]) ?? [] }
    /// A whole day of food for your targets (engine/src/15-planner.js).
    func planDay(target: DayPlan, meals: [String], seeds: [String: Int], seed: Int, mine: Bool, today: Bool = false) -> DayPlanResult? {
        let o: [String: Any] = ["target": ["kcal": target.kcal, "p": target.protein, "c": target.carbs, "f": target.fat],
                                "meals": meals, "seeds": seeds, "seed": seed, "mine": mine, "today": today]
        guard let d = try? JSONSerialization.data(withJSONObject: o), let txt = String(data: d, encoding: .utf8) else { return nil }
        return decode(DayPlanResult.self, "planDay", [txt])
    }
    /// A day (or the foods you picked on it) from the Diary as a saved day, each food kept as it was logged.
    func dayAsPlan(_ day: String, ids: [String], target: DayPlan?) -> DayPlanResult? {
        let t = target.map { ["kcal": $0.kcal, "p": $0.protein, "c": $0.carbs, "f": $0.fat] } ?? [:]
        let o: [String: Any] = ["date": day, "ids": ids, "target": t]
        guard let d = try? JSONSerialization.data(withJSONObject: o), let txt = String(data: d, encoding: .utf8) else { return nil }
        return decode(DayPlanResult.self, "dayAsPlan", [txt])
    }
    /// A day you built yourself (Foods › Saved days › New day): the foods you picked, each with its "meal", as a saved day.
    func dayFromItems(_ items: [[String: JSONValue]], date: String, target: DayPlan?) -> DayPlanResult? {
        var o: [String: JSONValue] = ["date": .string(date), "items": .array(items.map { .object($0) })]
        if let t = target { o["target"] = .object(["kcal": .number(t.kcal), "p": .number(t.protein), "c": .number(t.carbs), "f": .number(t.fat)]) }
        guard let s = text(o) else { return nil }
        return decode(DayPlanResult.self, "dayFromItems", [s])
    }
    func savedMeals() -> [SavedMeal] { decode([SavedMeal].self, "savedMeals") ?? [] }
    func food(_ id: String, meal: String) -> FoodInfo? { decode(FoodInfo.self, "food", [id, meal]) }
    func macros(_ id: String, qty: Double, unit: String) -> Macros? { decode(Macros.self, "macros", [id, qty, unit]) }
    func item(_ id: String, qty: Double, unit: String, meal: String) -> [String: JSONValue]? { json("item", [id, qty, unit, meal])?.object }
    func reamount(_ item: [String: JSONValue], qty: Double, unit: String) -> [String: JSONValue]? {
        guard let s = text(item) else { return nil }
        return json("reamount", [s, qty, unit])?.object
    }
    /// Items that use one of your changed foods or recipes (directly, inside a recipe or inside a logged meal), each
    /// redone with it as it is now, in the same order. names: id → (old name, new name), followed by items still
    /// called by the old one.
    func refreshItems(_ items: [[String: JSONValue]], ids: [String], names: [String: (String, String)] = [:]) -> [Refreshed] {
        guard !items.isEmpty else { return [] }
        let n = JSONValue.object(names.mapValues { .object(["from": .string($0.0), "to": .string($0.1)]) })
        let enc = { (v: JSONValue) in v.jsonText ?? "null" }
        return decode([Refreshed].self, "refreshItems", [enc(.array(items.map { .object($0) })), enc(.array(ids.map { .string($0) })), enc(n)]) ?? []
    }
    func amountText(_ qty: Double, _ unit: String) -> String { call("fmtAmt", [qty, unit]) ?? "" }
    func logMeal(_ id: String, meal: String, factor: Double = 1, separate: Bool = UserDefaults.standard.bool(forKey: "mealsSeparate")) -> [[String: JSONValue]] { (json("logMeal", [id, meal, factor, separate])?.array ?? []).compactMap { $0.object } }
    func toggleFavorite(_ id: String) -> JSONValue? { json("toggleFav", [id]) }
    /// What a photographed nutrition label says, from one or more readings of its text (engine/src/15-label.js).
    func readLabel(_ passes: [[LabelLine]]) -> LabelRead? {
        guard let d = try? JSONEncoder().encode(passes) else { return nil }
        return decode(LabelRead.self, "readLabel", [String(decoding: d, as: UTF8.self)])
    }
    /// Snap your plate (engine/src/15-plate.js): what to ask about the photo (it goes where the text says @PHOTO@), the
    /// foods in the answer, matched to the food list, and a food chosen by hand.
    func plateAsk(_ note: String) -> String? { call("plateAsk", [note]) }
    func plateRead(_ answer: String) -> PlateAnswer? { decode(PlateAnswer.self, "plateRead", [answer]) }
    func plateHit(_ id: String, qty: Double, unit: String) -> PlateHit? { decode(PlateHit.self, "plateHit", [id, qty, unit]) }
    func barcodeLocal(_ code: String) -> String? { decode(String.self, "barcodeLocal", [code]) }
    func validBarcode(_ code: String) -> Bool { sp.invokeMethod("validBarcode", withArguments: [code])?.toBool() ?? false }
    /// An Open Food Facts answer, read the way the web app reads it. Returns the food's id, or nil if it isn't usable.
    /// Open Food Facts search results, as rows (not saved until one is picked).
    func offSearchRows(_ json: String) -> [FoodHit] { decode([FoodHit].self, "offSearchRows", [json]) ?? [] }
    /// The online product you picked, kept like a scanned one: its id to open.
    func offPick(_ code: String) -> String? { json("offPick", [code])?["id"]?.string }
    func offProduct(_ json: String, code: String) -> String? {
        guard let r = self.json("offProduct", [json, code]) else { return nil }
        return r["id"]?.string
    }

    // MARK: Plan and maths

    func dayPlan(_ day: String) -> DayPlan? { decode(DayPlan.self, "dayPlan", [day]) }
    /// Several days' targets in one go.
    func dayPlans(_ days: [String]) -> [String: DayPlan] {
        guard let t = JSONValue.array(days.map { .string($0) }).jsonText else { return [:] }
        return decode([String: DayPlan].self, "dayPlans", [t]) ?? [:]
    }
    func trend(_ day: String) -> Double? { decode(Double.self, "trend", [day]) }
    func overview() -> Overview? { decode(Overview.self, "overview") }
    // Account sync: the web app's merge.
    func syncJoin(_ main: String, months: [String]) -> String {
        let m = (try? JSONSerialization.data(withJSONObject: months)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        return call("syncJoin", [main, m]) ?? "{}"
    }
    func syncHasData(_ text: String) -> Bool { sp.invokeMethod("syncHasData", withArguments: [text])?.toBool() ?? false }
    func syncMerge(local: String, cloud: String, cloudNewer: Bool) -> String { call("syncMerge", [local, cloud, cloudNewer]) ?? local }
    func nutrients(_ day: String) -> NutrientData? { decode(NutrientData.self, "nutrients", [day]) }
    func targets(_ day: String) -> TargetsData? { decode(TargetsData.self, "targets", [day]) }
    func kinds(of refs: [String]) -> [String: String] {
        guard let d = try? JSONEncoder().encode(refs), let t = String(data: d, encoding: .utf8) else { return [:] }
        return decode([String: String].self, "kindsOf", [t]) ?? [:]
    }
    func highIn(_ key: String, by: String, meal: String) -> HighIn? { decode(HighIn.self, "highIn", [key, by, meal]) }
    func weekReview(_ start: String = "") -> WeekReview? { decode(WeekReview.self, "weekReview", [start]) }
    func achievements() -> Achievements? { decode(Achievements.self, "achievements", [false]) }
    func prayer(lat: Double, lon: Double, fa: Double) -> PrayerTimes? { decode(PrayerTimes.self, "prayer", [lat, lon, fa]) }
    func cities() -> [City] { decode([City].self, "cities") ?? [] }
    func insights() -> Insights? { decode(Insights.self, "insights") }
    func applyRepeats() -> Int { Int(sp.invokeMethod("applyRepeats", withArguments: [])?.toInt32() ?? 0) }
    func dayScore(_ day: String) -> DayScore? { decode(DayScore.self, "dayScore", [day]) }
    /// A logged item's vitamins, minerals and fiber against your daily targets.
    func itemNutrientRows(_ item: [String: JSONValue]) -> [NutrientRow] {
        guard let s = text(item) else { return [] }
        return decode([NutrientRow].self, "itemNutrientRows", [s]) ?? []
    }
    func repeatKinds() -> [String: String] { decode([String: String].self, "repeatKinds") ?? [:] }
    func itemKinds(_ day: String) -> [String: String] { decode([String: String].self, "itemKinds", [day]) ?? [:] }
    func expenditureHistory(weeks: Int) -> [ExpPoint] { decode([ExpPoint].self, "expenditureHistory", [weeks]) ?? [] }
    func nutrientSources(_ key: String, day: String, days: Int) -> NutrientSources? { decode(NutrientSources.self, "nutrientSources", [key, day, days]) }
    /// A logged recipe's ingredients (its own copy for this day if adjusted, else the saved recipe).
    func recipeOf(_ item: [String: JSONValue]) -> [String: JSONValue]? {
        guard let t = text(item) else { return nil }
        return json("recipeOf", [t])?.object
    }
    /// The logged recipe with its ingredients for this day (nil goes back to the saved recipe).
    func applyRecipe(_ item: [String: JSONValue], _ rc: [String: JSONValue]?) -> [String: JSONValue]? {
        guard let t = text(item) else { return nil }
        return json("applyRecipe", [t, rc.flatMap { text($0) } ?? NSNull()])?.object
    }
    private func text(_ o: [String: JSONValue]) -> String? { JSONValue.object(o).jsonText }
    func progress() -> ProgressData? { decode(ProgressData.self, "progress") }
    func nutrition(days: Int) -> [NutritionDay] { decode([NutritionDay].self, "nutrition", [days]) ?? [] }
    func paceValue(_ dir: String, _ i: Int) -> Double { sp.invokeMethod("paceValue", withArguments: [dir, i])?.toDouble() ?? 0 }
    /// What the web app does on every open: a due weekly adjustment, reaching your goal, today's targets remembered.
    func tick() -> JSONValue? { json("tick") }
    /// Writes today's target from your current plan; true when it changed.
    func recordGoal() -> Bool { call("recordGoal") == "changed" }
    func undoTune() { _ = call("undoTune") }

    // MARK: Plan for someone else (the web app's guest calculator)

    /// Targets for someone else from their numbers (never your profile). `ready` is false until sex, age, height and weight are in.
    func guestPlan(_ guest: [String: JSONValue]) -> GuestPlan? {
        guard let t = text(guest) else { return nil }
        return decode(GuestPlan.self, "guestPlan", [t])
    }

    // MARK: Possible duplicates (the web app's own rules)

    /// Your own foods that look like copies of each other, each group most-logged first.
    func dupGroups() -> [[DupFood]] { decode([[DupFood]].self, "dupGroups") ?? [] }
    /// Keeps one food and moves everything that used the others over to it. True when something was merged.
    func mergeFoods(keep: String, drop: [String]) -> Bool {
        guard let d = try? JSONEncoder().encode(drop) else { return false }
        return call("mergeFoods", [keep, String(decoding: d, as: UTF8.self)]) != nil
    }
}

/// One of your own foods in a group of possible copies.
struct DupFood: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let unit: String
    let g: Double?
    let kcal: Double
    let p: Double
    let c: Double
    let f: Double
    /// Times logged in the last 120 days.
    let uses: Int
}

// MARK: - What the engine sends back

struct FoodHit: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let sub: String?
    let via: String?
    let fav: Bool?
    let est: Bool?
    let recipe: Bool?
    let custom: Bool?
    let kind: String?
    // quick adds from your recent foods
    let quick: Bool?
    let kcal: Double?
    let protein: Double?
    let carbs: Double?
    let fat: Double?
    // your usual (or a sensible) serving, for one-tap add
    let off: Bool?
    let q: Double?
    let u: String?
    let amt: String?
    let usual: Bool?
    let verified: Bool?
    /// Where its numbers come from: lab, label, estimate, yours or recipe.
    let trust: String?
    // in My foods: what it is (mine, recipe or meal), a saved meal's id and size, and how often you've logged it
    let type: String?
    let mealId: String?
    let count: Int?
    let uses: Int?

    enum CodingKeys: String, CodingKey { case id, name, sub, via, fav, est, recipe, custom, kind, quick, kcal, protein, carbs, fat, off, q, u, amt, usual, verified, trust, type, mealId, count, uses }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        quick = try c.decodeIfPresent(Bool.self, forKey: .quick)
        kcal = try c.decodeIfPresent(Double.self, forKey: .kcal)
        protein = try c.decodeIfPresent(Double.self, forKey: .protein)
        carbs = try c.decodeIfPresent(Double.self, forKey: .carbs)
        fat = try c.decodeIfPresent(Double.self, forKey: .fat)
        // a quick add has no id: make one from everything that tells two apart (two rows sharing an id show stale)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "q|\(name)|\(kcal ?? 0)|\(protein ?? 0)|\(carbs ?? 0)|\(fat ?? 0)"
        sub = try c.decodeIfPresent(String.self, forKey: .sub)
        via = try c.decodeIfPresent(String.self, forKey: .via)
        fav = try c.decodeIfPresent(Bool.self, forKey: .fav)
        est = try c.decodeIfPresent(Bool.self, forKey: .est)
        recipe = try c.decodeIfPresent(Bool.self, forKey: .recipe)
        custom = try c.decodeIfPresent(Bool.self, forKey: .custom)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        off = try c.decodeIfPresent(Bool.self, forKey: .off)
        q = try c.decodeIfPresent(Double.self, forKey: .q)
        u = try c.decodeIfPresent(String.self, forKey: .u)
        amt = try c.decodeIfPresent(String.self, forKey: .amt)
        usual = try c.decodeIfPresent(Bool.self, forKey: .usual)
        verified = try c.decodeIfPresent(Bool.self, forKey: .verified)
        trust = try c.decodeIfPresent(String.self, forKey: .trust)
        type = try c.decodeIfPresent(String.self, forKey: .type)
        mealId = try c.decodeIfPresent(String.self, forKey: .mealId)
        count = try c.decodeIfPresent(Int.self, forKey: .count)
        uses = try c.decodeIfPresent(Int.self, forKey: .uses)
    }
}

struct SavedMeal: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let kcal: Double
    let n: Int
}

struct FoodUnit: Decodable, Hashable, Sendable {
    let label: String; let g: Double; let text: String?
    var mine: Bool? = nil      // a portion you saved yourself
    var weight: Bool? = nil    // g, oz, kg, lb or ml (rather than a size or serving)
    var display: String { text ?? label }
}

struct FoodInfo: Decodable, Sendable {
    struct Serving: Decodable, Sendable { let qty: Double; let unit: String }
    struct Per100: Decodable, Sendable { let kcal: Double?; let p: Double?; let c: Double?; let f: Double?; let fib: Double?; let sug: Double?; let sat: Double?; let na: Double? }
    let id: String
    let name: String
    let cat: String?
    let units: [FoodUnit]
    let def: Serving
    let fav: Bool
    let est: Bool
    let recipe: Bool
    let custom: Bool
    let per100: Per100
}

struct Macros: Decodable, Equatable, Sendable { let kcal: Double; let protein: Double; let carbs: Double; let fat: Double; let g: Double }
/// One item from refreshItems: whether it uses the changed food, whether its numbers changed, and the item redone.
struct Refreshed: Decodable, Sendable { let hit: Bool; let changed: Bool; let item: JSONValue }

/// Your data, written out as JSON once, off the main thread, by whichever needs it first (the save file or the engine).
/// Encoding everything on the main thread after every change held the app up for a moment with a lot of data.
final class EncodedData: @unchecked Sendable {
    private let value: [String: JSONValue]
    private let lock = NSLock()
    private var done = false
    private var result: Data?
    init(_ value: [String: JSONValue]) { self.value = value }
    /// nil if it couldn't be encoded (then nothing is written or handed over).
    var data: Data? {
        lock.lock(); defer { lock.unlock() }
        if !done { result = JSONValue.object(value).encoded(); done = true }
        return result
    }
}

/// The Plan screens' numbers, straight from the web app's maths.
struct Overview: Decodable, Equatable, Sendable {
    struct Energy: Decodable, Equatable, Sendable {
        struct Parts: Decodable, Equatable, Sendable { let bmr: Double; let life: Double; let steps: Double; let train: Double }
        let tdee: Double; let source: String; let w: Double?; let calc: Double?; let level: String?; let parts: Parts?
    }
    struct Measured: Decodable, Equatable, Sendable {
        let ready: Bool; let calDays: Int; let days: Int?; let coverage: Double?; let partial: Int?; let span: Int; let needCal: Int; let needSpan: Int
        let intake: Double?; let rateKgWk: Double?; let tdee: Double?
    }
    struct Pace: Decodable, Equatable, Sendable { let dir: String; let kg: Double; let i: Int }
    struct Plan: Decodable, Equatable, Sendable {
        let target: Double; let protein: Double; let carbs: Double; let fat: Double; let pace: Pace; let warn: String; let eta: String
        let etaISO: String?   // the day you reach your goal at this pace
        let ref: Double; let refWhy: String; let proteinPerKg: Double; let fatPerKg: Double; let kind: String; let custom: Bool
        struct Ranges: Decodable, Equatable, Sendable { let protein: [Double]; let fat: [Double] }
        let ranges: Ranges?
    }
    struct Training: Decodable, Equatable, Sendable { let days: Int; let type: String; let minutes: Int; let intensity: String }
    struct Profile: Decodable, Equatable, Sendable { let sex: String?; let birthYear: Int?; let heightCm: Double?; let bodyFat: Double?; let steps: Int?; let training: Training? }
    let ready: Bool
    let kg: Double?
    let unit: String
    let adaptive: Bool
    let adjustKcal: Double?
    let tuneWhy: String?
    /// The last weekly adjustment, until it's undone or replaced.
    struct Tune: Decodable, Equatable, Sendable { let change: Double?; let goal: Bool?; let hold: Bool?; let at: Double? } // at: the day number it happened
    let tune: Tune?
    let profile: Profile
    let age: Int?
    let goalKg: Double?
    let rates: [String: [Double]]
    let energy: Energy?
    let measured: Measured
    let plan: Plan?
}

struct ProgressData: Decodable, Equatable, Sendable {
    struct Point: Decodable, Equatable, Sendable, Identifiable {
        let date: String; let kg: Double; let trend: Double; let x: Bool; let note: String; let kcal: Double?; var id: String { date }
        /// The day as a date and as a number, worked out here once: the chart asks for every point's on each redraw.
        let at: Date; let n: Int
        enum CodingKeys: String, CodingKey { case date, kg, trend, x, note, kcal }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            date = try c.decode(String.self, forKey: .date); kg = try c.decode(Double.self, forKey: .kg); trend = try c.decode(Double.self, forKey: .trend)
            x = try c.decode(Bool.self, forKey: .x); note = try c.decode(String.self, forKey: .note); kcal = try c.decodeIfPresent(Double.self, forKey: .kcal)
            at = Day.date(date); n = Day.number(date)
        }
    }
    struct Week: Decodable, Equatable, Sendable, Identifiable { let start: String; let label: String; let n: Int; let avg: Double; let lo: Double; let hi: Double; let kcal: Double?; let delta: Double?; var id: String { start } }
    let points: [Point]
    let weeks: [Week]
    struct Window: Decodable, Equatable, Sendable { let from: String; let to: String; let guess: Bool }
    let cycle: [Window]?
    let down: Bool?
    let goalKg: Double?
    let now: Double?
    let unit: String
}

struct NutritionDay: Decodable, Equatable, Sendable, Identifiable {
    let date: String; let kcal: Double; let protein: Double; let carbs: Double; let fat: Double; let target: Double?; let proteinTarget: Double?
    var id: String { date }
    /// The day as a date, worked out once (as in ProgressData.Point).
    let at: Date
    enum CodingKeys: String, CodingKey { case date, kcal, protein, carbs, fat, target, proteinTarget }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date); kcal = try c.decode(Double.self, forKey: .kcal); protein = try c.decode(Double.self, forKey: .protein)
        carbs = try c.decode(Double.self, forKey: .carbs); fat = try c.decode(Double.self, forKey: .fat)
        target = try c.decodeIfPresent(Double.self, forKey: .target); proteinTarget = try c.decodeIfPresent(Double.self, forKey: .proteinTarget)
        at = Day.date(date)
    }
}

struct NutrientData: Decodable, Equatable, Sendable {
    struct Group: Decodable, Equatable, Sendable { let key: String; let label: String }
    struct Row: Decodable, Equatable, Sendable { let key: String; let label: String; let unit: String; let group: String; let v: Double; let cov: Double; let goal: Double?; let hi: Double? }
    struct Low: Decodable, Equatable, Sendable { let key: String; let label: String; let pct: Double }
    let items: Int
    let groups: [Group]
    let rows: [Row]
    let low: [Low]
}

struct WeekReview: Decodable, Equatable, Sendable {
    let start: String; let label: String; let n: Int; let kcal: Double; let protein: Double; let tg: Double?; let pg: Double?
    let best: String?; let onTarget: Int; let train: Int; let trainOn: Bool; let dw: Double?
}

struct Achievements: Decodable, Equatable, Sendable {
    struct Item: Decodable, Equatable, Sendable { let t: String; let got: Bool; let p: String }
    let streak: Int
    let list: [Item]
}

struct PrayerTimes: Decodable, Equatable, Sendable {
    let fajr: Double; let maghrib: Double; let fajrNext: Double
}
struct City: Decodable, Equatable, Sendable, Hashable { let name: String; let lat: Double; let lon: Double; let fa: Double }

struct Insights: Decodable, Equatable, Sendable {
    struct Item: Decodable, Equatable, Sendable { let t: String; let d: Double; let s: String; let note: String }
    let n: Int
    let items: [Item]
}

struct DayScore: Decodable, Equatable, Sendable {
    struct Part: Decodable, Equatable, Sendable { let label: String; let pts: Double; let max: Double; let note: String }
    let score: Int; let grade: String; let parts: [Part]
}

struct ExpPoint: Decodable, Equatable, Sendable, Identifiable {
    let date: String; let tdee: Double?; let intake: Double?; let target: Double?; let trend: Double?
    var id: String { date }
}
struct NutrientSources: Decodable, Equatable, Sendable {
    struct Item: Decodable, Equatable, Sendable { let name: String; let v: Double; let times: Int }
    let unit: String; let label: String; let list: [Item]
}

/// A planned day: meals with foods and amounts, the totals against your targets, and vitamins and minerals covered.
struct DayPlanResult: Codable, Sendable, Equatable {
    struct Totals: Codable, Sendable, Equatable { let kcal: Double; let protein: Double; let carbs: Double; let fat: Double }
    struct Item: Codable, Sendable, Equatable, Hashable, Identifiable {
        let ref: String; let name: String; let qty: Double; let unit: String; let g: Double; let amt: String; let kind: String
        let kcal: Double; let protein: Double; let carbs: Double; let fat: Double; let usual: Bool
        /// A food saved from the Diary: the logged item itself, so it goes back in exactly as it was.
        var raw: JSONValue? = nil
        var id: String { ref }
    }
    struct Meal: Codable, Sendable, Equatable, Identifiable {
        let meal: String; let name: String; let on: Bool; let items: [Item]
        let kcal: Double; let protein: Double; let carbs: Double; let fat: Double
        var id: String { meal }
    }
    struct Micro: Codable, Sendable, Equatable, Identifiable { let key: String; let label: String; let pct: Double; var id: String { key } }
    let target: Totals
    let total: Totals
    let meals: [Meal]
    let micros: [Micro]
    let met: Int
}

struct NutrientRow: Decodable, Equatable, Sendable, Identifiable {
    let key: String; let label: String; let unit: String; let v: Double; let goal: Double?; let hi: Double?
    var id: String { key }
}

struct HighIn: Decodable, Equatable, Sendable { let label: String; let unit: String; let rows: [HighInRow] }

/// A food rich in a nutrient: how much one serving (or 100 kcal) has, and what share of your target that is.
struct HighInRow: Decodable, Equatable, Sendable, Identifiable {
    let hit: FoodHit
    let v: Double
    let sub: String
    let pct: Double?
    var id: String { hit.id }
}

/// A recipe as a web page describes it (schema.org Recipe).
struct PageRecipe: Decodable, Equatable, Sendable {
    let name: String
    let servings: Int?
    let lines: [String]
}

/// One ingredient line, matched: the food, the amount and its calories, or not found / nothing to count.
struct ImportedLine: Decodable, Equatable, Sendable, Identifiable {
    let id = UUID()
    let line: String
    let ok: Bool
    let skip: Bool?
    let sure: Bool?
    let food: String?
    let name: String?
    let kind: String?
    let qty: Double?
    let unit: String?
    let amt: String?
    let kcal: Double?
    let item: [String: JSONValue]?
    enum CodingKeys: String, CodingKey { case line, ok, skip, sure, food = "id", name, kind, qty, unit, amt, kcal, item }
}

/// Someone else's plan: maintenance, target and macros, from the same maths as yours.
struct GuestPlan: Decodable, Equatable, Sendable {
    let ready: Bool
    let dir: String
    let i: Int
    let rates: [String: [Double]]
    let unit: String
    var tdee: Double? = nil
    var target: Double? = nil
    var protein: Double? = nil
    var carbs: Double? = nil
    var fat: Double? = nil
    var level: String? = nil
    var warn: String? = nil
}
