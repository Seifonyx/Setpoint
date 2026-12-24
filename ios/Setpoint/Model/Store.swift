import Foundation
import Observation

/// All of Setpoint's data, in the web app's format, saved as one file on this iPhone.
/// The food log and weigh-ins are kept decoded for speed; everything else stays as JSON until a screen needs it.
@MainActor
@Observable
final class Store {
    /// The one copy of your data (the screens, Siri and Shortcuts all use it).
    static let shared = Store()
    /// Everything but the food log, weigh-ins, water and sync, which are kept apart (below): those change all day, and
    /// each change of root redraws every screen that reads a setting from it. `whole` puts them back together.
    private(set) var root: [String: JSONValue] = [:]
    /// Sync bookkeeping, only on this iPhone: who's signed in, when it last synced, changes not uploaded yet. Written
    /// to the file with the rest, but kept out of root: it changes after every upload, and no screen that shows your
    /// data should redraw for that.
    private(set) var sync: [String: JSONValue] = [:]
    /// Goes up on every change you make (for haptics).
    private(set) var changeCount = 0
    /// What the last change was, so the haptic matches it: adding, removing, or changing something.
    enum ChangeKind { case add, remove, edit }
    private(set) var changeKind = ChangeKind.edit
    /// Goes up on changes the Diary list should animate (rows sliding in and out). Not on a drag: the list has already
    /// put the row where you let go, and a second animation over its own is what made drops jolt.
    private(set) var rowsChange = 0
    /// Foods added a moment ago (the Diary lights them up).
    private(set) var justAdded: Set<String> = []
    /// Something Siri or a shortcut asked the app to open.
    var request: AppRequest?
    private(set) var food: [String: [FoodItem]] = [:]
    private(set) var entries: [WeighIn] = []
    private(set) var water: [String: Double] = [:]
    /// The last change, so it can be undone from the banner.
    private(set) var undoLabel: String?
    private var undoSnap: Snapshot?
    private var undoAction: (() -> Void)?
    private let demo: Bool
    @ObservationIgnored private let engine = Engine.shared
    /// Goes up on every change (the engine and the screens use it to stay current).
    private(set) var version = 0
    /// The food list is loaded (search works).
    private(set) var foodsReady = false
    /// Each day's targets from the web app's maths (flexible week, training days, diet breaks included).
    private(set) var plans: [String: DayPlan] = [:]
    /// The Plan screens' numbers.
    private(set) var overview: Overview?

    /// addFoodHere: the tab bar's + on the Diary, for the day it shows (the others are always for today).
    enum AppRequest: Equatable { case addFood, addFoodHere, scan, logWeight }

    private struct Snapshot { var food: [String: [FoodItem]]; var entries: [WeighIn]; var water: [String: Double] }

    init() {
        demo = ProcessInfo.processInfo.arguments.contains("-demo")
        if demo, let url = Bundle.main.url(forResource: "Demo", withExtension: "json"), let data = try? Data(contentsOf: url) {
            load(Self.shiftedToToday(data))
        } else if let data = try? Data(contentsOf: Self.fileURL) {
            load(data)
        }
    }

    /// Screenshot data ends "today", whenever the screenshots are taken: every date moves by the same number of days.
    private static func shiftedToToday(_ data: Data) -> Data {
        let text = String(decoding: data, as: UTF8.self)
        guard let re = try? NSRegularExpression(pattern: "\\d{4}-\\d{2}-\\d{2}") else { return data }
        let all = re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
        guard let last = all.filter({ $0 <= "2100" }).max() else { return data }
        let shift = Day.number(Day.today) - Day.number(last)
        guard shift != 0 else { return data }
        var out = "", i = text.startIndex
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(m.range, in: text) else { continue }
            out += text[i..<r.lowerBound]; out += Day.add(String(text[r]), shift); i = r.upperBound
        }
        out += text[i...]
        return Data(out.utf8)
    }

    // MARK: Files

    private static var folder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static var fileURL: URL { folder.appendingPathComponent("setpoint.json") }
    static var photosURL: URL { folder.appendingPathComponent("photos.json") }

    private func load(_ data: Data) {
        if let o = JSONValue.parse(data)?.object { load(o) }
    }
    /// Takes a whole copy of your data. keepSync: the copy was made here (the engine's, or from before an undo), so
    /// where syncing stands now is what counts, not what the copy says.
    private func load(_ whole: [String: JSONValue], keepSync: Bool = false) {
        var o = whole
        let sy = o.removeValue(forKey: "sync")?.object
        if !keepSync { sync = sy ?? [:] }
        for k in ["food", "entries", "water"] { o.removeValue(forKey: k) }
        root = o
        food = (whole["food"]?.object ?? [:]).mapValues { ($0.array ?? []).compactMap { $0.object }.map(FoodItem.init(raw:)) }
        entries = (whole["entries"]?.array ?? []).compactMap { $0.object }.map(WeighIn.init(raw:)).sorted { $0.date < $1.date }
        water = (whole["water"]?.object ?? [:]).compactMapValues { $0.number }
        reportedWeights = weightsByDay
    }
    private var weightsByDay: [String: Double] { Dictionary(entries.map { ($0.date, $0.kg) }, uniquingKeysWith: { a, _ in a }) }
    /// Tells Health what changed in the last 14 days: logged, edited, deleted or undone, from here or another device.
    private func reportWeights() {
        let now = weightsByDay
        guard now != reportedWeights else { return }
        let from = Day.number(Day.today) - 14
        var changes: [String: Double?] = [:]
        for d in Set(now.keys).union(reportedWeights.keys) where now[d] != reportedWeights[d] && Day.number(d) >= from { changes[d] = now[d] }
        reportedWeights = now
        if !changes.isEmpty { onWeighIns?(changes) }
    }

    private func save(quiet: Bool = false) {
        if signedIn { stampItems(quiet: quiet || lastCloud == nil) }
        // The heavy part (encoding everything, writing the file, handing it to the engine, which then refreshes every
        // screen) waits until a drag, swipe or slide-in has finished, so it never lands mid-animation. Several quick
        // changes are written once. Leaving the app or making a backup writes straight away (flushSave).
        if !quiet { pendingLoud = true; edits += 1 }
        pendingData = true
        writeSoon()
    }
    private func writeSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.flushSave()
        }
    }
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var pendingLoud = false
    /// Your data itself changed, not only the sync bookkeeping (then the engine and the screens have nothing new to take in).
    @ObservationIgnored private var pendingData = false
    @ObservationIgnored private var writing: Task<Void, Never>?
    /// Goes up with every change of yours as it's made (version waits for the save): tells work that was waiting for
    /// something (the engine, the network) that your data moved on meanwhile.
    @ObservationIgnored private(set) var edits = 0

    /// Writes a waiting save now (if there is one).
    func flushSave() {
        guard let task = saveTask else { return }
        task.cancel(); saveTask = nil
        let quiet = !pendingLoud, data = pendingData
        pendingLoud = false; pendingData = false
        var all = whole
        if signedIn && data {
            // Something you changed (not just sync bookkeeping): mark it for upload, like the web app. Compared as it
            // is: foods that didn't change share their storage with the last copy, so this takes no time.
            let cloud = all.filter { Self.cloudKeys.contains($0.key) }
            if let last = lastCloud, cloud != last, !quiet {
                sync["updatedAt"] = .number(Self.nowMs); sync["dirty"] = .bool(true)
                all["sync"] = .object(sync)
                onDirty?()
            }
            lastCloud = cloud
        }
        // written out as text once, off the main thread, by whichever needs it first: the file or the engine
        let snapshot = EncodedData(all)
        if !demo {
            // one write after another (a newer save never lands before an older one); nothing is written if it
            // couldn't be encoded, so the file is never replaced by an empty one
            let url = Self.fileURL, before = writing
            writing = Task.detached(priority: .userInitiated) { await before?.value; if let d = snapshot.data { try? d.write(to: url, options: .atomic) } }
        }
        guard data else { return } // only the bookkeeping: every screen already shows what it should
        version += 1
        reportWeights()
        let v = version
        engine.stage(snapshot, version: v) // taken in before the engine's next job, whoever asks
        Task { [engine] in
            await engine.applyStaged()
            // a change to your plan: today's target is written down now, and the app takes the engine's copy
            if await engine.recordGoal() { await self.adoptEngineState(); return }
            // the days on screen get their new targets in one go (never an empty moment that falls back to old numbers)
            let fresh = await engine.dayPlans(Array(self.plans.keys))
            // only when a target actually moved: setting the same numbers again still redraws every screen that reads them
            if self.plans != fresh { self.plans = fresh }
            await self.refreshOverview()
        }
    }

    /// Everything, as it's kept in the file and handed to the engine.
    private var whole: [String: JSONValue] {
        var o = root
        o["food"] = .object(food.filter { !$0.value.isEmpty }.mapValues { .array($0.map { .object($0.raw) }) })
        o["entries"] = .array(entries.map { .object($0.raw) })
        o["water"] = .object(water.mapValues { .number($0) })
        if !sync.isEmpty { o["sync"] = .object(sync) }
        return o
    }

    // MARK: Account sync (see Account.swift)

    /// Signed in to a Setpoint account: changes are stamped and uploaded.
    var signedIn = false { didSet { if signedIn != oldValue { lastCloud = nil; itemSnaps = nil } } }
    @ObservationIgnored var onDirty: (() -> Void)?
    /// Weigh-ins that changed (day → kg, or nil when deleted), for Apple Health (Health.mirror). Recent days only.
    @ObservationIgnored var onWeighIns: (([String: Double?]) -> Void)?
    /// The weigh-ins as last reported (day → kg). Loading data sets it without reporting, so only changes count.
    @ObservationIgnored private var reportedWeights: [String: Double] = [:]
    /// The parts that sync, as they were at the last save (to tell a real change from sync bookkeeping).
    @ObservationIgnored private var lastCloud: [String: JSONValue]?
    @ObservationIgnored private var itemSnaps: [String: ItemSnap]?
    static var nowMs: Double { (Date().timeIntervalSince1970 * 1000).rounded() }
    static let cloudKeys = ["v", "entries", "phases", "food", "measures", "myFoods", "favs", "offFoods", "recipes", "meals", "repeats", "water",
                            "portions", "del", "goals", "dayType", "dayMode", "fast", "settings", "profile", "guest", "ios"]
    var schema: Int { Int(root["v"]?.number ?? 1) }

    nonisolated private static func text(_ v: JSONValue) -> String {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(v)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
    /// Notes which foods are new or changed (a fresh "u" time) and which were deleted (kept in "del"), so two phones merge right.
    /// Each food is compared with how it was at the last save as it is (no encoding: writing every food out as text on
    /// every change took a noticeable moment with a year of food).
    private func stampItems(quiet: Bool) {
        var del = root["del"]?.object ?? [:]
        let now = Self.nowMs, prev = itemSnaps
        var next: [String: ItemSnap] = [:]
        next.reserveCapacity(prev?.count ?? 0)
        for (day, list) in food {
            for i in list.indices {
                let id = list[i].id
                var raw = list[i].raw
                if let prev, !quiet, !Self.same(prev[id], day, raw) {
                    raw["u"] = .number(now)
                    food[day]?[i].raw = raw
                }
                next[id] = ItemSnap(day: day, raw: raw)
                if del[id] != nil { del.removeValue(forKey: id) } // it's back (undo)
            }
        }
        if let prev, !quiet { for id in prev.keys where next[id] == nil { del[id] = .number(now) } }
        itemSnaps = next
        if del != root["del"]?.object { root["del"] = .object(del) }
    }
    /// A food as it was at the last save: its day and its fields.
    private struct ItemSnap { let day: String; let raw: [String: JSONValue] }
    /// The same food on the same day, its last-changed time ("u") aside.
    private static func same(_ old: ItemSnap?, _ day: String, _ raw: [String: JSONValue]) -> Bool {
        guard let old, old.day == day else { return false }
        if old.raw == raw { return true } // unchanged foods share their storage, so this is quick
        return old.raw.filter { $0.key != "u" } == raw.filter { $0.key != "u" }
    }
    func syncValue(_ key: String) -> JSONValue? { sync[key] }
    /// Sync bookkeeping (who's signed in, when it last synced): saved quietly, so it never counts as a change to upload.
    func setSync(_ change: (inout [String: JSONValue]) -> Void) {
        var sy = sync; change(&sy)
        if sy != sync { sync = sy; writeSoon() }
    }
    /// The parts of your data that sync (not this phone's screen state), as the web app's cloudData().
    func cloudDataText() async -> String {
        let all = whole.filter { Self.cloudKeys.contains($0.key) }
        return await Task.detached(priority: .userInitiated) { Store.text(.object(all)) }.value
    }
    /// What gets uploaded: the main document (everything but food) and the food log by month, with each month's
    /// signature. Taken as it is now, then written out as text off the main thread (it's all of your data).
    func cloudParts() async -> (main: String, months: [String: String], sigs: [String: String]) {
        var main = whole.filter { Self.cloudKeys.contains($0.key) }
        main.removeValue(forKey: "food")
        var months: [String: [String: JSONValue]] = [:]
        for (day, list) in food where !list.isEmpty { months[String(day.prefix(7)), default: [:]][day] = .array(list.map { .object($0.raw) }) }
        let m = main, mo = months
        return await Task.detached(priority: .utility) {
            let texts = mo.mapValues { Store.text(.object($0)) }
            return (main: Store.text(.object(m)), months: texts, sigs: texts.mapValues { Account.sig($0) })
        }.value
    }
    func monthSigs() async -> [String: String] { await cloudParts().sigs }
    /// Takes the cloud's copy (or the merge of both) for everything that syncs; keeps this phone's screen state.
    /// edits: where your changes stood when this copy was put together. False (and nothing taken) if you changed
    /// something since, so a food added while the app was still syncing is never written over.
    func applyCloud(_ text: String, updatedAt: Double, edits was: Int) async -> Bool {
        guard let o = await engine.read(text) else { return true } // read off the main thread: it's all of your data
        guard edits == was else { return false }
        var next = whole
        for k in Self.cloudKeys { if let x = o[k] { next[k] = x } }
        load(next, keepSync: true)
        sync["updatedAt"] = .number(updatedAt)
        clearUndo()
        save(quiet: true)
        return true
    }
    /// Just signed in: notes your data as it is now, so the next change is known to be one.
    func startWatching() { save(quiet: true) }

    // MARK: The engine

    /// On launch (and coming back to the app): load the food list, then do what the web app does on every open.
    func start() async {
        save()
        await eng.loadFoods()
        foodsReady = await eng.foodsReady
        await tick()
    }
    func tick() async {
        // Foods set to repeat every day are added to today (as the web app does on every open).
        if await eng.applyRepeats() > 0 { await adoptEngineState() }
        guard let t = await eng.tick(), let label = Self.tuneLabel(t) else { await refreshOverview(); return }
        await adoptEngineState()
        undoSnap = nil
        undoLabel = label
        undoAction = { [weak self] in
            guard let self else { return }
            Task { await self.eng.undoTune(); await self.adoptEngineState() }
        }
    }
    /// Undo the last weekly target adjustment (from the Plan screen, any time until the next one).
    func undoTargetChange() async {
        await eng.undoTune()
        await adoptEngineState()
        await refreshOverview()
        clearUndo()
        changeKind = .edit
    }
    private static func tuneLabel(_ t: JSONValue) -> String? {
        if t["goal"]?.bool == true { return String(localized: "Goal reached! Your target is now maintenance") }
        if t["hold"]?.bool == true { return nil }
        guard let c = t["change"]?.number, c != 0 else { return nil }
        return c > 0 ? String(localized: "Target raised by \(Fmt.kcal(abs(c))) kcal") : String(localized: "Target lowered by \(Fmt.kcal(abs(c))) kcal")
    }
    /// The engine changed something itself (goals remembered, a weekly adjustment): take its copy.
    func adoptEngineState() async {
        flushSave()
        let was = edits
        guard let o = await engine.state() else { return }
        // something you changed while it was being read: that newer copy is handed over first, then asked for again
        if edits != was { await adoptEngineState(); return }
        load(o, keepSync: true)
        save()
    }
    /// Only when a number moved: setting the same overview again redrew Plan and You (mid-slide when opening Plan).
    func refreshOverview() async {
        let o = await eng.overview()
        if o != overview { overview = o }
    }
    func refreshPlan(_ day: String) async {
        if let p = await eng.dayPlan(day), plans[day] != p { plans[day] = p }
    }
    /// Change part of your data (profile, settings, favorites…) and save.
    // Settings, profile and plan changes aren't animations: they're handed over at once (flushSave), so every screen
    // shows the new plan straight away.
    func setRoot(_ key: String, _ value: JSONValue) { root[key] = value; save(); flushSave() }
    /// The iPhone app's own synced data (root.ios), like saved days.
    func ios(_ key: String) -> JSONValue? { root["ios"]?[key] }
    func setIos(_ change: (inout [String: JSONValue]) -> Void) {
        var o = root["ios"]?.object ?? [:]; change(&o); root["ios"] = .object(o); save()
    }
    /// Your own minimum (goal) and maximum (hi) for a nutrient; nil goes back to the recommended ones.
    func setNutTarget(_ key: String, _ range: TargetsData.Range?) {
        setProfile { p in
            var t = p["nutT"]?.object ?? [:]
            if let r = range { t[key] = .object(["goal": r.goal.map { .number($0) } ?? .null, "hi": r.hi.map { .number($0) } ?? .null]) }
            else { t[key] = nil }
            p["nutT"] = .object(t)
        }
    }
    /// Your own maximum for calories or a macro (kcal, p, c, f), if you set one.
    func macroMax(_ key: String) -> Double? { root["profile"]?.object?["nutT"]?.object?[key]?.object?["hi"]?.number }
    func setProfile(_ change: (inout [String: JSONValue]) -> Void) {
        var p = root["profile"]?.object ?? [:]; change(&p); root["profile"] = .object(p); save(); flushSave()
    }
    func setSetting(_ key: String, _ value: JSONValue?) {
        var s = root["settings"]?.object ?? [:]; s[key] = value; root["settings"] = .object(s); save(); flushSave()
    }
    private var eng: Engine { flushSave(); return engine }
    var engineRef: Engine { flushSave(); return engine } // a change still waiting is handed over first

    /// Foods for a day, as the web app adds them: today gets the time, days still to come are planned.
    /// planned: added with the Plan button (not eaten yet: ticked off in the Diary when it is).
    func add(_ items: [[String: JSONValue]], to day: String, label: String? = nil, planned: Bool = false) {
        guard !items.isEmpty else { return }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        let ms = JSONValue.number((Date().timeIntervalSince1970 * 1000).rounded())
        let new = items.map { raw -> FoodItem in
            var r = raw
            if r["id"]?.string == nil { r["id"] = .string(Ids.new()) }
            // days still to come are always planned; today too while Add food is in plan mode (tick them off later)
            if day > Day.today || planned { r["plan"] = .bool(true); r.removeValue(forKey: "t") }
            else if day == Day.today, r["t"] == nil { r["t"] = .string(now) }
            r["u"] = ms
            return FoodItem(raw: r)
        }
        remember(label ?? (planned ? String(localized: "Planned \(new.count) foods") : String(localized: "Added \(new.count) foods")), .add)
        food[day, default: []].append(contentsOf: new)
        save()
        // the rows you just added glow for a moment in the Diary
        justAdded = Set(new.map(\.id))
        Task { try? await Task.sleep(for: .seconds(1.6)); justAdded = [] }
    }
    func replace(_ item: FoodItem, with raw: [String: JSONValue], on day: String) {
        remember(String(localized: "Amount changed"))
        guard var list = food[day], let i = list.firstIndex(where: { $0.id == item.id }) else { return }
        var r = raw; r["u"] = .number((Date().timeIntervalSince1970 * 1000).rounded())
        list[i] = FoodItem(raw: r); food[day] = list
        save()
    }

    var isEmpty: Bool { food.isEmpty && entries.isEmpty }

    // MARK: Import / export (the web app's backup file)

    enum ImportError: LocalizedError {
        case notSetpoint
        var errorDescription: String? { String(localized: "That isn't a Setpoint backup.") }
    }

    /// Replaces everything with a backup from the web app (Settings › Back up). Photos are kept aside for later.
    func importBackup(_ data: Data) throws {
        guard var o = JSONValue.parse(data)?.object,
              o["entries"] != nil || o["food"] != nil else { throw ImportError.notSetpoint }
        var photos: [String: JSONValue] = [:]
        for k in ["foodPhotos", "bodyPhotos"] { if let p = o.removeValue(forKey: k) { photos[k] = p } }
        for k in ["app", "exported", "version"] { o.removeValue(forKey: k) }
        if !photos.isEmpty, let pd = JSONValue.object(photos).encoded() { try? pd.write(to: Self.photosURL, options: .atomic) }
        if !photos.isEmpty { PhotoLibrary.shared.reload() }
        load(o)
        undoSnap = nil; undoLabel = nil
        save()
    }

    /// Saves a meal's foods so they can be logged again in one tap (state.meals, like the web app).
    func saveMeal(_ name: String, items: [FoodItem]) {
        let clean: [JSONValue] = items.prefix(40).map { it in
            var c = it.raw; for k in ["id", "meal", "t", "plan", "u"] { c.removeValue(forKey: k) }; return .object(c)
        }
        var all = root["meals"]?.array ?? []
        all.append(.object(["id": .string("m" + Ids.new()), "name": .string(String(name.prefix(40))), "items": .array(clean)]))
        root["meals"] = .array(all)
        remember(String(localized: "Meal saved"))
        save()
    }

    /// Everything on this iPhone, gone (after signing out, so the cloud copy stays).
    func eraseAll() {
        load([:])
        clearUndo()
        try? FileManager.default.removeItem(at: Self.photosURL)
        PhotoLibrary.shared.reload()
        PlateAI.turnOff()
        save()
    }

    /// A backup in the same format the web app writes, so it can be restored there too.
    func exportBackup() throws -> URL {
        flushSave()
        save()
        var o = whole
        o["app"] = .string("Setpoint")
        o["exported"] = .string(ISO8601DateFormatter().string(from: Date()))
        if let pd = try? Data(contentsOf: Self.photosURL), let po = JSONValue.parse(pd)?.object {
            for (k, v) in po { o[k] = v }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("setpoint-backup-\(Day.today).json")
        guard let d = JSONValue.object(o).encoded() else { throw CocoaError(.fileWriteUnknown) }
        try d.write(to: url, options: .atomic)
        return url
    }

    // MARK: Settings the diary needs

    private var settings: [String: JSONValue] { root["settings"]?.object ?? [:] }
    var unit: String { settings["unit"]?.string == "lb" ? "lb" : "kg" }

    var meals: [MealCategory] {
        let custom = (settings["meals"]?.array ?? []).compactMap { v -> MealCategory? in
            guard let k = v["k"]?.string, let n = v["n"]?.string else { return nil }
            return MealCategory(key: k, name: n)
        }
        let base = !custom.isEmpty ? custom : [MealCategory(key: "breakfast", name: String(localized: "Breakfast")), MealCategory(key: "lunch", name: String(localized: "Lunch")),
                MealCategory(key: "dinner", name: String(localized: "Dinner")), MealCategory(key: "snacks", name: String(localized: "Snacks"))]
        // Ramadan mode: breakfast becomes Suhoor and dinner becomes Iftar.
        guard ramadanOn else { return base }
        return base.map { m in
            m.key == "breakfast" ? MealCategory(key: m.key, name: String(localized: "Suhoor")) : m.key == "dinner" ? MealCategory(key: m.key, name: String(localized: "Iftar")) : m
        }
    }
    var ramadanOn: Bool { settings["ramadan"]?["on"]?.bool == true }
    func mealKey(of item: FoodItem) -> String {
        let keys = meals.map(\.key)
        return keys.contains(item.meal) ? item.meal : (keys.last ?? "snacks")
    }

    var waterGoal: Double {
        if let g = settings["waterGoal"]?.number { return g }
        switch root["profile"]?["sex"]?.string { case "male": return 2500; case "female": return 2000; default: return 2200 }
    }
    var waterSizes: [Double] {
        let s = (settings["waterSizes"]?.array ?? []).compactMap { $0.number }
        return s.count == 4 ? s : [250, 330, 500, 1000]
    }

    // MARK: A day

    func items(_ day: String) -> [FoodItem] { food[day] ?? [] }
    /// What counts towards a day: food you ate. Planned food only counts on days still to come.
    func eaten(_ day: String) -> [FoodItem] { day > Day.today ? items(day) : items(day).filter { !$0.isPlanned } }

    func totals(_ day: String) -> Totals {
        let its = eaten(day)
        if its.isEmpty, let k = entry(day)?.kcal { return Totals(kcal: k) }
        return its.reduce(into: Totals()) { t, f in t.kcal += f.kcal; t.protein += f.protein; t.carbs += f.carbs; t.fat += f.fat }
    }

    /// The day's targets as the web app recorded them (the newest ones on or before that day), with training days.
    func plan(_ day: String) -> DayPlan? {
        guard let goals = root["goals"]?.object, let key = goals.keys.filter({ $0 <= day }).max(), let g = goals[key] else { return nil }
        var p = DayPlan(kcal: g["k"]?.number ?? 0, protein: g["p"]?.number ?? 0, carbs: g["c"]?.number ?? 0, fat: g["f"]?.number ?? 0)
        if let td = g["td"]?.array?.compactMap({ $0.number }).map({ Int($0) }), !td.isEmpty, let tx = g["tx"]?.number, let rx = g["rx"]?.number {
            let override = root["dayType"]?[day]?.string
            let train = override.map { $0 == "t" } ?? td.contains(Day.weekday(day))
            let dk = train ? tx : -rx
            p.kcal += dk
            p.carbs = max(0, ((p.carbs + dk / 4) / 5).rounded() * 5)
            p.training = train
        }
        return p.kcal > 0 ? p : nil
    }

    func entry(_ day: String) -> WeighIn? { entries.last(where: { $0.date == day }) }
    /// The last weigh-ins up to a day (the Diary's little line), looked for from the end: the newest are what's needed.
    func recentWeights(to day: String, _ n: Int = 14) -> [Double] {
        Array(entries.reversed().lazy.filter { $0.date <= day && !$0.excluded }.map(\.kg).prefix(n)).reversed()
    }
    func waterOn(_ day: String) -> Double { water[day] ?? 0 }

    // MARK: Changes (each can be undone from the banner)

    private func remember(_ label: String, _ kind: ChangeKind = .edit) {
        changeKind = kind
        changeCount += 1
        rowsChange += 1
        undoSnap = Snapshot(food: food, entries: entries, water: water)
        undoAction = nil
        undoLabel = label
    }
    func undo() {
        if let a = undoAction { undoAction = nil; undoLabel = nil; a(); return }
        guard let s = undoSnap else { return }
        food = s.food; entries = s.entries; water = s.water
        undoSnap = nil; undoLabel = nil
        save()
    }
    func clearUndo() { undoSnap = nil; undoAction = nil; undoLabel = nil }

    /// Possible duplicates: keep one of your foods and move your diary, recipes, meals and favorites over to it.
    /// Undo puts every food and every link back as it was.
    func mergeFoods(keep: DupFood, drop: [DupFood]) async {
        let before = whole
        guard await eng.mergeFoods(keep: keep.id, drop: drop.map(\.id)) else { return }
        await adoptEngineState()
        changeKind = .edit
        changeCount += 1
        rowsChange += 1
        undoSnap = nil
        undoLabel = String(localized: "Merged into \(keep.name)")
        undoAction = { [weak self] in
            guard let self else { return }
            self.load(before, keepSync: true)
            self.save(); self.flushSave()
        }
    }

    /// A change to one of your foods, recipes or meals carried to where it's used: diary foods (day → id → the food
    /// redone), and whole new lists for meals, repeats and saved days. One undo puts them all back as they were.
    func applyUses(food changes: [String: [String: [String: JSONValue]]], meals: JSONValue?, repeats: JSONValue?,
                   savedDays: JSONValue?, label: String) {
        let before = whole
        let ms = JSONValue.number(Self.nowMs)
        for (day, byID) in changes {
            guard var list = food[day] else { continue }
            for i in list.indices { if var r = byID[list[i].id] { r["u"] = ms; list[i] = FoodItem(raw: r) } }
            food[day] = list
        }
        if let meals { root["meals"] = meals }
        if let repeats { root["repeats"] = repeats }
        if let savedDays { var o = root["ios"]?.object ?? [:]; o["savedDays"] = savedDays; root["ios"] = .object(o) }
        changeKind = .edit
        changeCount += 1
        rowsChange += 1
        save(); flushSave()
        undoSnap = nil
        undoLabel = label
        undoAction = { [weak self] in
            guard let self else { return }
            self.load(before, keepSync: true)
            self.save(); self.flushSave()
        }
    }

    private func stamp(_ item: inout FoodItem) { item.raw["u"] = .number((Date().timeIntervalSince1970 * 1000).rounded()) }

    private func edit(_ day: String, _ id: String, _ change: (inout FoodItem) -> Void) {
        guard var list = food[day], let i = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[i]); stamp(&list[i])
        food[day] = list
        save()
    }

    func delete(_ item: FoodItem, on day: String) {
        remember(String(localized: "Removed \(item.displayName)"), .remove)
        food[day]?.removeAll { $0.id == item.id }
        save()
    }
    func addAnother(_ item: FoodItem, on day: String) {
        var c = item.copy(); stamp(&c)
        food[day, default: []].append(c)
        clearUndo(); save()
    }
    func move(_ item: FoodItem, to meal: String, on day: String) {
        edit(day, item.id) { $0.meal = meal }
    }
    /// Dragged in the Diary: put a food in a meal, just before another food (or at the end of the meal).
    func place(_ id: String, meal: String, before target: String?, on day: String) {
        guard id != target, var list = food[day], let i = list.firstIndex(where: { $0.id == id }) else { return }
        // no undo toast for a drag: dragging it back is the undo. Still a change, for the light haptic tap.
        changeKind = .edit
        changeCount += 1
        var item = list.remove(at: i)
        item.meal = meal; stamp(&item)
        if let t = target, let j = list.firstIndex(where: { $0.id == t }) { list.insert(item, at: j) }
        else if let last = list.lastIndex(where: { mealKey(of: $0) == meal }) { list.insert(item, at: last + 1) }
        else { list.append(item) }
        food[day] = list
        save()
    }
    /// Ticked by mistake: planned again (not counted, no time) until you tick it.
    func markPlanned(_ item: FoodItem, on day: String) {
        edit(day, item.id) { f in f.isPlanned = true; f.raw.removeValue(forKey: "t") }
    }
    func markEaten(_ item: FoodItem, on day: String) {
        edit(day, item.id) { f in
            f.isPlanned = false
            if day == Day.today { // saved as 24-hour "HH:mm" in Western digits, whatever the phone's language
                let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
                f.raw["t"] = .string(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0))
            }
        }
    }
    /// Every planned food in a meal ticked off at once (one undo).
    func markAllEaten(meal: String, on day: String) {
        markEaten(ids: Set(items(day).filter { $0.isPlanned && mealKey(of: $0) == meal }.map(\.id)), on: day)
    }
    /// Several planned foods ticked off at once (one undo). On today they get the time you ticked them.
    func markEaten(ids: Set<String>, on day: String) {
        guard !ids.isEmpty else { return }
        remember(String(localized: "Marked \(ids.count) as eaten"), .edit)
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        food[day] = food[day]?.map { f in
            guard ids.contains(f.id) else { return f }
            var g = f; g.isPlanned = false
            if day == Day.today { g.raw["t"] = .string(now) }
            return g
        }
        save()
    }
    /// A meal or recipe eaten as one entry, split into its foods in its place (same meal, time and planned state).
    func explode(_ item: FoodItem, into parts: [[String: JSONValue]], on day: String) {
        guard !parts.isEmpty, var list = food[day], let i = list.firstIndex(where: { $0.id == item.id }) else { return }
        remember(String(localized: "Split into \(parts.count) foods"), .edit)
        let made = parts.map { raw -> FoodItem in
            var r = raw
            r["id"] = .string(Ids.new()); r["meal"] = .string(item.meal)
            if let t = item.time { r["t"] = .string(t) } else { r.removeValue(forKey: "t") }
            if item.isPlanned { r["plan"] = .bool(true) } else { r.removeValue(forKey: "plan") }
            var f = FoodItem(raw: r); stamp(&f); return f
        }
        list.remove(at: i); list.insert(contentsOf: made, at: i)
        food[day] = list
        save()
    }
    /// Planned foods on a past day that were never ticked: the ones you didn't eat after all.
    func removePlanned(on day: String) {
        guard items(day).contains(where: \.isPlanned) else { return }
        remember(String(localized: "Removed what wasn't eaten"), .remove)
        food[day]?.removeAll { $0.isPlanned }
        save()
    }
    /// Planned and never ticked, on the last few days (yesterday first).
    func leftoverPlanned(days: Int = 3) -> [(day: String, items: [FoodItem])] {
        (1...days).map { Day.add(Day.today, -$0) }.compactMap { d in
            let p = items(d).filter { $0.isPlanned && !$0.isDailyTotal }
            return p.isEmpty ? nil : (d, p)
        }
    }
    /// Start or change a repeating food. It begins tomorrow (or today, at a time still to come), as in the web app.
    func saveRepeat(_ rec: [String: JSONValue], startsToday: Bool) {
        guard let id = rec["id"]?.string else { return }
        var list = (root["repeats"]?.array ?? []).compactMap { $0.object }
        if let i = list.firstIndex(where: { $0["id"]?.string == id }) { list[i] = rec } else { list.append(rec) }
        root["repeats"] = .array(list.map { .object($0) })
        var del = root["del"]?.object ?? [:]
        del.removeValue(forKey: "rp:" + id)
        let todayID = "rp" + id + Day.today.replacingOccurrences(of: "-", with: "")
        if !startsToday && !items(Day.today).contains(where: { $0.id == todayID }) { del[todayID] = .number(Self.nowMs) }
        root["del"] = .object(del)
        remember(String(localized: "Repeat saved"))
        save()
    }
    func stopRepeat(_ id: String) {
        root["repeats"] = .array((root["repeats"]?.array ?? []).filter { $0["id"]?.string != id })
        var del = root["del"]?.object ?? [:]; del["rp:" + id] = .number(Self.nowMs); root["del"] = .object(del)
        remember(String(localized: "Stopped repeating"), .remove)
        save()
    }

    /// The same food again in another meal on the same day.
    func copyToMeal(_ item: FoodItem, meal: String, on day: String) {
        var r = item.raw
        for k in ["id", "t", "u", "plan"] { r.removeValue(forKey: k) }
        r["meal"] = .string(meal)
        add([r], to: day, label: String(localized: "Copied \(item.displayName)"))
    }
    func copy(_ items: [FoodItem], to day: String) { copy(items, to: [day]) }
    /// Copies to several days at once (one undo). A day still to come gets them as planned, to tick off on the day.
    func copy(_ items: [FoodItem], to days: [String]) {
        let source = items.filter { !$0.isDailyTotal }
        guard !source.isEmpty, !days.isEmpty else { return }
        remember(days.count == 1 ? String(localized: "Copied \(source.count) foods") : String(localized: "Copied to \(days.count) days"), .add)
        for day in days {
            let copies = source.map { f -> FoodItem in
                var c = f.copy(); stamp(&c)
                if day > Day.today { c.isPlanned = true; c.raw.removeValue(forKey: "t") }
                return c
            }
            food[day, default: []].append(contentsOf: copies)
        }
        save()
    }
    func copyFromYesterday(meal: String, to day: String) -> Int {
        let prev = eaten(Day.add(day, -1)).filter { mealKey(of: $0) == meal && !$0.isDailyTotal }
        guard !prev.isEmpty else { return 0 }
        remember(String(localized: "Added from yesterday"), .add)
        food[day, default: []].append(contentsOf: prev.map { f -> FoodItem in var c = f.copy(meal: meal); stamp(&c); return c })
        save()
        return prev.count
    }
    func removeMeal(_ meal: String, on day: String) {
        remember(String(localized: "Meal cleared"), .remove)
        food[day]?.removeAll { mealKey(of: $0) == meal && !$0.isDailyTotal }
        save()
    }
    /// Several foods chosen in the Diary (Select) put back to planned at once (one undo): not counted until ticked.
    func markPlanned(ids: Set<String>, on day: String) {
        guard !ids.isEmpty else { return }
        remember(String(localized: "Planned \(ids.count) foods"), .edit)
        food[day] = food[day]?.map { f in
            guard ids.contains(f.id), !f.isDailyTotal else { return f }
            var g = f; g.isPlanned = true; g.raw.removeValue(forKey: "t"); stamp(&g)
            return g
        }
        save()
    }
    /// Several foods chosen in the Diary (Select), removed at once (one undo).
    func delete(ids: Set<String>, on day: String) {
        guard !ids.isEmpty else { return }
        remember(String(localized: "Removed \(ids.count) foods"), .remove)
        food[day]?.removeAll { ids.contains($0.id) }
        save()
    }
    /// Several foods moved to one meal at once (one undo), in the order they were in.
    func move(ids: Set<String>, to meal: String, on day: String) {
        guard !ids.isEmpty, var list = food[day] else { return }
        remember(String(localized: "Moved \(ids.count) foods"))
        var moving: [FoodItem] = []
        list.removeAll { f in
            guard ids.contains(f.id) else { return false }
            var g = f; g.meal = meal; stamp(&g); moving.append(g); return true
        }
        if let last = list.lastIndex(where: { mealKey(of: $0) == meal }) { list.insert(contentsOf: moving, at: last + 1) }
        else { list.append(contentsOf: moving) }
        food[day] = list
        save()
    }

    /// A refeed ('f') or diet break ('b') day: eat at maintenance that day (the engine's dayPlan works out how).
    func dayMode(_ day: String) -> String? { root["dayMode"]?.object?[day]?.string }
    /// Turns a day's refeed (or diet break) on or off. The time it changed goes in "del" ("dm+:" on, "dm:" off), so
    /// syncing with another phone keeps the newest choice instead of bringing a removed one back.
    func setDayMode(_ mode: String?, on day: String) {
        var modes = root["dayMode"]?.object ?? [:], del = root["del"]?.object ?? [:]
        modes[day] = mode.map { .string($0) }
        del[(mode == nil ? "dm:" : "dm+:") + day] = .number(Self.nowMs)
        root["dayMode"] = .object(modes); root["del"] = .object(del)
        save(); flushSave()
    }
    /// Training or rest, just for this day (your weekly training days set the rest).
    func setTraining(_ on: Bool, on day: String) {
        var types = root["dayType"]?.object ?? [:]
        types[day] = .string(on ? "t" : "r")
        root["dayType"] = .object(types)
        save(); flushSave()
    }

    /// Time, meal and note from the food's details (amounts change in Phase 2, with the food list).
    func updateDetails(_ item: FoodItem, on day: String, time: String?, meal: String, note: String) {
        remember(String(localized: "Food updated"))
        edit(day, item.id) { f in
            if let time { f.raw["t"] = .string(time) } else { f.raw.removeValue(forKey: "t") }
            f.meal = meal
            let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
            if n.isEmpty { f.raw.removeValue(forKey: "note") } else { f.raw["note"] = .string(String(n.prefix(140))) }
        }
    }
    func dailyTotals(_ day: String) -> [FoodItem] { items(day).filter(\.isDailyTotal) }

    func logWeight(_ kg: Double, on day: String, note: String, excluded: Bool, kcal: Double?? = nil, quiet: Bool = false) {
        if !quiet { remember(String(localized: "Weight saved"), .add) } // quiet: brought in from Apple Health, no undo toast
        var raw = entry(day)?.raw ?? [:]
        // The day's calories as one total (for days you didn't log food), like the web app.
        if let k = kcal { if let k { raw["kcal"] = .number(min(10000, k.rounded())) } else { raw.removeValue(forKey: "kcal") } }
        raw["date"] = .string(day)
        raw["kg"] = .number((kg * 10000).rounded() / 10000)
        raw["note"] = .string(note)
        if excluded { raw["x"] = .bool(true) } else { raw.removeValue(forKey: "x") }
        entries.removeAll { $0.date == day }
        entries.append(WeighIn(raw: raw))
        entries.sort { $0.date < $1.date }
        save()
    }
    func deleteWeight(on day: String) {
        remember(String(localized: "Weight deleted"), .remove)
        entries.removeAll { $0.date == day }
        save()
    }
    func addWater(_ ml: Double, on day: String) {
        remember(String(localized: "Water added"), .add)
        water[day] = max(0, (water[day] ?? 0) + ml)
        if water[day] == 0 { water.removeValue(forKey: day) }
        save()
    }
}
