import SwiftUI

struct DiaryView: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var day = Day.today
    @State private var weightSheet = false
    @State private var waterSheet = false
    @State private var pickDay = false
    @AppStorage("leftoverSeen") private var leftoverSeen = ""
    /// Build-server screenshots show the card only when asked (-open leftover), so the other Diary shots stay the same.
    private static let showLeftovers = !ProcessInfo.processInfo.arguments.contains("-demo") || UserDefaults.standard.string(forKey: "open") == "leftover"
    @State private var copying: [FoodItem]?
    @State private var adding: AddJob?
    @State private var openFood: FoodItem?
    @State private var mealActions = MealActions()
    @State private var score: DayScore?
    @State private var kinds: [String: String] = [:]
    @State private var showScore = false
    /// Select (⋯ › Select): tick several foods, then move, copy, mark eaten or planned, save as a day or delete them together.
    @State private var selecting = false
    @State private var selected: Set<String> = []
    /// Save as a day (⋯, or Select › Save): the foods going into a new saved day, and its name.
    @State private var saving: [String]?
    @State private var dayName = ""
    @State private var savedNote = false
    @State private var nutrientRoute: NutrientRoute? = ["nutrient", "highin"].contains(UserDefaults.standard.string(forKey: "open") ?? "") ? .one("fe") : nil // build-server screenshots
    @Environment(\.layoutDirection) private var direction
    @Binding var importing: Bool
    @Environment(Account.self) private var account

    var body: some View {
        NavigationStack {
            List {
                if store.isEmpty {
                    Section {
                        EmptyState(art: .plate, title: "Your diary starts here",
                                   message: "Log your first food or weigh-in. If you've used Setpoint before, sign in under You and your data comes back.",
                                   action: (title: "Add food", run: { adding = AddJob(meal: mealNow) }))
                        Button("Import a backup file", systemImage: "square.and.arrow.down") { importing = true }
                            .font(.brand(.subheadline, .semibold)).frame(maxWidth: .infinity)
                    }
                }
                if day == Day.today, let build = UpdateCheck.shared.available {
                    Section { UpdateBanner(build: build) }
                }
                if day == Day.today && (store.ramadanOn || Calendar(identifier: .islamicUmmAlQura).component(.month, from: Date()) == 9) {
                    Section { RamadanBanner() }
                }
                if day == Day.today, leftoverSeen != Day.today, Self.showLeftovers, let left = store.leftoverPlanned().first {
                    Section { LeftoverCard(day: left.day, items: left.items) { review in
                        leftoverSeen = Day.today
                        if review { day = left.day }
                    } }
                }
                Section {
                    SummaryPager(day: day, totals: store.totals(day), plan: store.plans[day] ?? store.plan(day)) { nutrientRoute = $0 }
                }
                Section {
                    HStack(spacing: 12) {
                        WeightTile(entry: store.entry(day), unit: store.unit, recent: store.entries.filter { $0.date <= day && !$0.excluded }.suffix(14).map(\.kg)) { weightSheet = true }
                        WaterTile(ml: store.waterOn(day), goal: store.waterGoal) { store.addWater(store.waterSizes[0], on: day) } open: { waterSheet = true }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                if day == Day.today && !store.isEmpty && store.items(day).isEmpty && store.dailyTotals(day).isEmpty {
                    Section { FreshDay { adding = AddJob(meal: mealNow) } }
                }
                let totalsSaved = store.dailyTotals(day)
                if !totalsSaved.isEmpty {
                    Section {
                        ForEach(totalsSaved) { f in
                            LabeledContent { Text(Fmt.kcal(f.kcal)).monospacedDigit() } label: {
                                Text("Daily total")
                                Text("Calories saved with your weigh-in")
                            }
                            .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { store.delete(f, on: day) } }.tint(Brand.danger) }
                        }
                    }
                }
                Section {
                    MealRows(day: day, copying: $copying, kinds: kinds, open: $openFood, actions: mealActions,
                             selecting: selecting, selected: $selected) { adding = AddJob(meal: $0) }
                }
            }
            .tabRoot(.diary) // tapping Diary again comes back here (and to today)
            .modifier(MealDialogs(day: day, copying: $copying, open: $openFood, actions: mealActions))
            .overlay { OptionsMenuLayer(actions: mealActions) } // a food's or meal's options, right by its row
            .modifier(MenuScroller(actions: mealActions))
            .listSectionSpacing(10)
            .environment(\.defaultMinListRowHeight, 1) // the thin row closing each meal's card
            .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: store.rowsChange) // rows slide in and out as you log (not after a drag: the list has settled it already)
            .brandList()
            .shrinksTabBar()
            // pull down: bring in what you logged on another device (and save anything waiting here)
            .refreshable { await account.syncNow() }
            .navigationTitle(selecting ? selectTitle : title)
            .navigationSubtitle(subtitle)
            .toolbar {
                if selecting {
                    ToolbarItem(placement: .topBarLeading) {
                        // the foods you can see (a folded meal's stay out, so nothing hidden gets deleted)
                        let closed = Set((UserDefaults.standard.string(forKey: "closedMeals") ?? "").split(separator: ",").map(String.init))
                        let all = Set(dayFoods.filter { !closed.contains(store.mealKey(of: $0)) }.map(\.id))
                        Button {
                            withAnimation(.snappy) { selected = selected == all ? [] : all }
                        } label: { Text(selected == all && !all.isEmpty ? LocalizedStringKey("Deselect all") : LocalizedStringKey("Select all")) }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { endSelecting() }.buttonStyle(.glassProminent).tint(Brand.green)
                    }
                } else {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Previous day", systemImage: "chevron.backward") { step(-1) }
                        Button("Next day", systemImage: "chevron.forward") { step(1) }
                            .disabled(day >= Day.add(Day.today, 14))
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Choose day", systemImage: "calendar") { pickDay = true }
                        dayMenu
                    }
                }
            }
            // floats over the list instead of pushing it up: the list never resizes when it comes and goes, so a
            // swipe or a drag under way isn't jolted (or cancelled) by it
            .overlay(alignment: .bottom) {
                if selecting { selectionBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
                else if savedNote { savedBanner }
                else { UndoBanner().animation(.snappy, value: store.undoLabel) }
            }
            .onChange(of: day) { if selecting { endSelecting() } }
            .alert("Save as a day", isPresented: Binding(get: { saving != nil }, set: { if !$0 { saving = nil } })) {
                TextField("Name", text: $dayName)
                Button("Save") { saveDay() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("It goes in Foods › Saved days, ready to add to any day in one tap.") }
            .contentMargins(.bottom, selecting ? 130 : 64, for: .scrollContent) // room to scroll the last food clear of it (or of the Select bar)
            .sheet(isPresented: $weightSheet) { WeightSheet(day: day) }
            .sheet(isPresented: $waterSheet) { WaterSheet(day: day) }
            .sheet(isPresented: $pickDay) { DayPickerSheet(day: $day) }
            .sheet(item: Binding(get: { copying.map(CopyJob.init) }, set: { copying = $0?.items })) { job in
                CopyDaySheet(items: job.items, from: day)
            }
            .sensoryFeedback(.selection, trigger: day)
            .sensoryFeedback(.success, trigger: savedNote) { _, now in now }
            .sheet(item: $adding) { job in AddFoodSheet(meal: job.meal, day: day, startScan: job.scan) }
            .sheet(item: $openFood) { f in FoodDetailSheet(food: f, day: day, kind: kinds[f.id]) }
            .onChange(of: store.request) { _, r in
                handle(r)
            }
            .task { handle(store.request) }
            // the Diary's tab tapped while it's already showing: back to today (the system scrolls it to the top)
            .onChange(of: TabMemory.shared.diaryToday) {
                if day != Day.today { withAnimation(.snappy) { day = Day.today }; store.clearUndo() }
            }
            .task(id: "\(day)|\(store.version)") {
                // runs after every save: only what really changed is set, so an unchanged day isn't redrawn (a redraw
                // landing just as you start the next drag or swipe is what made it hitch)
                await store.refreshPlan(day)
                let s = await store.engineRef.dayScore(day), k = await store.engineRef.itemKinds(day)
                if s != score { score = s }
                if k != kinds { kinds = k }
            }
            .navigationDestination(item: $nutrientRoute) { r in
                switch r {
                case .all: NutrientsView(day: day)
                case .one(let k): NutrientSourcesView(key: k, day: day)
                }
            }
            .sheet(isPresented: $showScore) { if let sc = score { DayScoreSheet(score: sc) } }
            .task { let f = UserDefaults.standard.string(forKey: "sheet"); if f == "weight" { weightSheet = true } else if f == "add" { adding = AddJob(meal: "lunch") } } // build-server screenshots
        }
    }

    // MARK: ⋯ and Select

    /// The day's foods (not a total saved with a weigh-in).
    private var dayFoods: [FoodItem] { store.items(day).filter { !$0.isDailyTotal } }
    private var picked: [FoodItem] { dayFoods.filter { selected.contains($0.id) } }
    private var selectTitle: String { selected.isEmpty ? String(localized: "Select foods") : String(localized: "\(selected.count) selected") }
    /// Losing weight: only then does a refeed change anything (at maintenance or gaining you already eat that much).
    private var cutting: Bool { (store.overview?.plan?.pace.kg ?? 0) < 0 }

    /// ⋯ at the top right: everything you can do with the day.
    private var dayMenu: some View {
        Menu {
            let all = dayFoods, mode = store.dayMode(day), plan = store.plans[day] ?? store.plan(day)
            if !all.isEmpty {
                Button("Select", systemImage: "checkmark.circle") { withAnimation(.snappy) { selected = []; selecting = true } }
            }
            Section {
                // Refeed: eat at maintenance this day, the extra as carbs. A diet break set on the web stays switchable.
                if mode == "b" {
                    Button("Diet break", systemImage: "checkmark.circle.fill") { store.setDayMode(nil, on: day) }
                        .accessibilityValue(Text("On"))
                } else if cutting || mode == "f" {
                    // a plain button with a tick when it's on (a switch in a menu didn't take the tap)
                    Button("Refeed day", systemImage: mode == "f" ? "checkmark.circle.fill" : "fork.knife.circle") {
                        withAnimation(.snappy) { store.setDayMode(mode == "f" ? nil : "f", on: day) }
                    }
                    .accessibilityValue(Text(mode == "f" ? "On" : "Off"))
                    .accessibilityIdentifier("refeed-day")
                }
                // your weekly training days set this; switch just this day
                if let train = plan?.training {
                    Button("Training day", systemImage: train ? "checkmark.circle.fill" : "dumbbell") { store.setTraining(!train, on: day) }
                        .accessibilityValue(Text(train ? "On" : "Off"))
                }
            }
            if !all.isEmpty {
                Section {
                    if day == Day.today {
                        Button("Plan tomorrow like today", systemImage: "calendar.badge.plus") { store.copy(all, to: [Day.add(day, 1)]) }
                    }
                    Button("Copy this day to…", systemImage: "calendar.badge.clock") { copying = all }
                    Button("Save as a day", systemImage: "bookmark") { dayName = ""; saving = all.map(\.id) }
                    ShareLink(item: shareText) { Label("Share day", systemImage: "square.and.arrow.up") }
                }
            }
        } label: { Label("More", systemImage: "ellipsis") }
        .accessibilityIdentifier("diary-more")
    }

    /// While selecting: what to do with the ticked foods, floating above the tab bar.
    private var selectionBar: some View {
        let list = picked, none = list.isEmpty
        return HStack(spacing: 6) {
            Menu {
                ForEach(store.meals) { m in
                    Button(m.name) { withAnimation(.snappy) { store.move(ids: selected, to: m.key, on: day) }; endSelecting() }
                }
            } label: { barLabel("Move", "arrow.right.circle") }
            .disabled(none)
            Button { copying = list; endSelecting() } label: { barLabel("Copy", "calendar.badge.plus") }
                .disabled(none)
            if day <= Day.today && list.contains(where: \.isPlanned) {
                Button {
                    withAnimation(.snappy) { store.markEaten(ids: Set(list.filter(\.isPlanned).map(\.id)), on: day) }; endSelecting()
                } label: { barLabel("Eaten", "checkmark.circle") }
            }
            // back to planned: not counted until ticked off (a day still to come is all planned already)
            if day <= Day.today && list.contains(where: { !$0.isPlanned }) {
                Button {
                    withAnimation(.snappy) { store.markPlanned(ids: Set(list.filter { !$0.isPlanned }.map(\.id)), on: day) }; endSelecting()
                } label: { barLabel(LocalizedStringKey(String(localized: "Plan (verb)", defaultValue: "Plan")), "clock") }
                .accessibilityIdentifier("select-plan")
            }
            Button { dayName = ""; saving = list.map(\.id); endSelecting() } label: { barLabel("Save", "bookmark") }
                .disabled(none)
                .accessibilityIdentifier("select-save")
            Button(role: .destructive) {
                withAnimation(.snappy) { store.delete(ids: selected, on: day) }; endSelecting()
            } label: { barLabel("Delete", "trash").foregroundStyle(none ? Brand.ink2 : Brand.danger) }
            .disabled(none)
            .accessibilityIdentifier("select-delete")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 16).padding(.bottom, 8)
    }
    private func barLabel(_ l: LocalizedStringKey, _ icon: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold))
            Text(l).font(.brand(.caption2, .semibold))
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(.rect)
    }
    private func endSelecting() { withAnimation(.snappy) { selecting = false; selected = [] } }

    private func saveDay() {
        guard let ids = saving else { return }
        let name = dayName, on = day
        Task {
            guard await SavedDays.save(day: on, ids: ids, name: name, store) else { return }
            withAnimation(.snappy) { savedNote = true }
        }
    }
    /// After Save as a day: where it went, for a moment.
    private var savedBanner: some View {
        Label("Saved to Foods › Saved days", systemImage: "bookmark.fill")
            .font(.brand(.subheadline, .medium)).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 16).padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task {
                // (longer in UI tests: on a slow build-server Mac one look at the screen takes about 3 s)
                try? await Task.sleep(for: .seconds(ProcessInfo.processInfo.arguments.contains("-uitest") ? 8 : 3))
                withAnimation(.snappy) { savedNote = false }
            }
            .accessibilityIdentifier("saved-day-note")
    }

    /// Siri, a widget or a control asked for something: always on today.
    private func handle(_ r: Store.AppRequest?) {
        guard let r else { return }
        store.request = nil
        if r != .addFoodHere { day = Day.today }
        switch r {
        case .addFood, .addFoodHere: adding = AddJob(meal: mealNow)
        case .scan: adding = AddJob(meal: mealNow, scan: true)
        case .logWeight: weightSheet = true
        }
    }

    private func gradeColor(_ g: String) -> Color { g == "A" ? Brand.green : g == "B" ? Brand.water : g == "C" ? Brand.amber : Brand.over }

    /// The day as plain text, for Messages, Notes or a coach.
    private var shareText: String {
        let t = store.totals(day)
        var lines = [Day.date(day).formatted(.dateTime.weekday(.wide).month(.wide).day()),
                     "\(Fmt.kcal(t.kcal)) kcal · P \(Fmt.grams(t.protein)) g · C \(Fmt.grams(t.carbs)) g · F \(Fmt.grams(t.fat)) g"]
        for m in store.meals {
            let list = store.items(day).filter { $0.meal == m.key }
            guard !list.isEmpty else { continue }
            lines.append("")
            lines.append(m.name)
            lines += list.map { "• \($0.displayName) · \(Fmt.kcal($0.kcal)) kcal" }
        }
        if let w = store.entry(day) { lines.append(""); lines.append(String(localized: "Weight") + ": \(Fmt.weight(w.kg, unit: store.unit)) \(store.unit)") }
        return lines.joined(separator: "\n")
    }

    private func swiped(_ v: DragGesture.Value) {
        let dx = v.translation.width
        guard abs(dx) > 60, abs(dx) > abs(v.translation.height) * 1.5 else { return }
        let forward = direction == .rightToLeft ? dx > 0 : dx < 0 // swipe towards the start of the line for the next day
        if forward && day >= Day.add(Day.today, 14) { return }
        step(forward ? 1 : -1)
    }

    private func step(_ n: Int) {
        withAnimation(.snappy) { day = Day.add(day, n) }
        store.clearUndo()
    }

    private var title: String {
        switch day {
        case Day.today: String(localized: "Today")
        case Day.add(Day.today, -1): String(localized: "Yesterday")
        case Day.add(Day.today, 1): String(localized: "Tomorrow")
        default: Day.date(day).formatted(.dateTime.weekday(.wide))
        }
    }
    /// The meal for the time of day (your own categories: the first one).
    private var mealNow: String {
        let h = Calendar.current.component(.hour, from: Date()), keys = store.meals.map(\.key)
        let guess = h < 11 ? "breakfast" : h < 16 ? "lunch" : h < 21 ? "dinner" : "snacks"
        return keys.contains(guess) ? guess : (keys.first ?? "snacks")
    }
    private var subtitle: String {
        if ProcessInfo.processInfo.arguments.contains("-movelog") { return MoveLog.shared.text } // build-server drag test
        let date = Day.date(day).formatted(.dateTime.day().month(.wide).year())
        // a refeed or diet break changes the day's target, so it says so under the date
        switch store.dayMode(day) {
        case "f": return date + " · " + String(localized: "Refeed day")
        case "b": return date + " · " + String(localized: "Diet break")
        default: return date
        }
    }
}

struct AddJob: Identifiable { let meal: String; var scan = false; var id: String { meal + (scan ? "|scan" : "") } }

/// Wraps the foods being copied so a sheet can be shown for them.
struct CopyJob: Identifiable {
    let items: [FoodItem]
    var id: String { items.map(\.id).joined(separator: ",") }
}

// MARK: - Summary

/// The top of the Diary: swipe between the calorie dial and your vitamins and minerals.
/// Where a tap on the vitamins card goes: everything, or one nutrient's sources.
enum NutrientRoute: Hashable { case all, one(String) }

struct SummaryPager: View {
    let day: String
    let totals: Totals
    let plan: DayPlan?
    var openNutrient: (NutrientRoute) -> Void = { _ in }
    @Environment(Store.self) private var store
    private var plannedKcal: Double { day > Day.today ? 0 : store.items(day).filter { $0.isPlanned && !$0.isDailyTotal }.reduce(0) { $0 + $1.kcal } }
    @State private var page = UserDefaults.standard.string(forKey: "page") == "micros" ? 1 : 0 // build-server screenshots
    @ScaledMetric(relativeTo: .body) private var pagerHeight: CGFloat = 208 // grows with the iPhone's text size

    var body: some View {
        VStack(spacing: 10) {
            TabView(selection: $page) {
                SummaryCard(totals: totals, plan: plan, planned: plannedKcal).tag(0)
                MicrosCard(day: day, open: openNutrient).tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: pagerHeight)
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { i in
                    Capsule().fill(i == page ? Brand.green : Brand.ink2.opacity(0.25)).frame(width: i == page ? 18 : 6, height: 6)
                }
            }
            .animation(.snappy, value: page)
            .accessibilityHidden(true)
        }
        .padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: page)
    }
}

struct SummaryCard: View {
    let totals: Totals
    let plan: DayPlan?
    /// Planned and not ticked yet: shown under the dial, so you see where the day will end.
    var planned: Double = 0

    /// The dial and its numbers, sized together: 184pt with slimmer rings keeps the number as big as before.
    static let dial: CGFloat = 184

    var body: some View {
        // side by side: the dial on one side, the three macros stacked on the other (about 100pt shorter than stacked)
        HStack(spacing: 18) {
            ZStack {
                CalorieDial(eaten: totals.kcal, target: plan?.kcal,
                            protein: plan.map { (totals.protein, $0.protein) }, carbs: plan.map { (totals.carbs, $0.carbs) }, fat: plan.map { (totals.fat, $0.fat) },
                            lineWidth: 15, ringWidth: 4, ringGap: 7)
                    .frame(width: Self.dial, height: Self.dial)
                    .environment(\.layoutDirection, .leftToRight) // a gauge fills the same way in Arabic (and keeps its end dot on the arc)
                    .opacity(DialHandoff.shared.flying && !DialHandoff.shared.fading ? 0 : 1) // the sign-in dial lands here, then this fades in under it
                    .animation(.easeOut(duration: 0.18), value: DialHandoff.shared.fading)
                    .onChange(of: DialValues(totals: totals, plan: plan), initial: true) { DialHandoff.shared.targetValues = $1 }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { DialHandoff.shared.target = $0 }
                    .accessibilityIdentifier("diary-dial")
                // inside the rings: what's left. The number sits on the ring's exact centre; its small label rides above it.
                Group {
                    if let plan {
                        let left = plan.kcal - totals.kcal
                        Text(Fmt.kcal(abs(left))).font(Brand.num(42, .bold)).foregroundStyle(left >= 0 ? Brand.ink : Brand.over)
                            .contentTransition(.numericText()).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                            .overlay(alignment: .top) {
                                Text(left >= 0 ? LocalizedStringKey("left") : LocalizedStringKey("over"))
                                    .font(.brand(.caption2, .semibold)).foregroundStyle(left >= 0 ? Brand.ink2 : Brand.over).textCase(.uppercase).tracking(1.3)
                                    .fixedSize().alignmentGuide(.top) { $0[.bottom] }
                            }
                    } else {
                        Text(Fmt.kcal(totals.kcal)).font(Brand.num(42, .bold)).contentTransition(.numericText()).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                            .overlay(alignment: .top) {
                                Text("eaten").font(.brand(.caption2, .semibold)).foregroundStyle(Brand.ink2).textCase(.uppercase).tracking(1.3)
                                    .fixedSize().alignmentGuide(.top) { $0[.bottom] }
                            }
                    }
                }
                .frame(maxWidth: 100)
                // in the opening at the bottom of the dial: eaten of target
                Text(plan.map { "\(Fmt.kcal(totals.kcal)) / \(Fmt.kcal($0.kcal)) kcal" } ?? String(localized: "kcal"))
                    .font(.brand(.caption, .medium)).foregroundStyle(Brand.ink2).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 104)
                    .offset(y: Self.dial * 0.45) // in the opening, clear of the arc's two ends
                if planned > 0 {
                    Text("+\(Fmt.kcal(planned)) planned").font(.brand(.caption, .semibold)).foregroundStyle(Brand.blue).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 110)
                        .offset(y: Self.dial * 0.45 + 16)
                        .accessibilityLabel(Text("\(Fmt.kcal(planned)) kcal planned, not eaten yet"))
                }
            }
            .frame(width: Self.dial, height: Self.dial)
            .contentShape(Rectangle())
            .onTapGesture { if plan != nil { explain = true } } // tap the dial: how your target is worked out
            if let plan {
                VStack(alignment: .leading, spacing: 10) {
                    MacroBar(label: "Protein", value: totals.protein, target: plan.protein, color: Brand.protein, key: "p")
                    MacroBar(label: "Carbs", value: totals.carbs, target: plan.carbs, color: Brand.carbs, key: "c")
                    MacroBar(label: "Fat", value: totals.fat, target: plan.fat, color: Brand.fat, key: "f")
                }
                .frame(maxWidth: .infinity)
            } else {
                Text("Set up your plan in You › Plan to see your targets here.").font(.brand(.footnote)).foregroundStyle(Brand.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: totals)
        .overlay(alignment: .top) {
            if let c = cheer {
                Text(c).font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.green)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(Brand.card, in: .rect(cornerRadius: Radius.chip))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .overlay {
            // the logging moment: what you just added floats up out of the dial
            if let g = gained {
                Text("+\(Fmt.kcal(g)) kcal").font(Brand.num(26, .semibold)).foregroundStyle(Brand.green).monospacedDigit()
                    .offset(y: rise ? -90 : -10).opacity(rise ? 0 : 1)
                    .allowsHitTesting(false)
            }
        }
        .scaleEffect(pulse ? 1.025 : 1)
        .onChange(of: totals) { old, new in
            if new.kcal > old.kcal + 1 && !reduceMotion {
                gained = new.kcal - old.kcal; rise = false
                withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { pulse = true }
                withAnimation(.easeOut(duration: 1.4).delay(0.35)) { rise = true }
                Task { try? await Task.sleep(for: .milliseconds(220)); withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { pulse = false } }
                Task { try? await Task.sleep(for: .seconds(1.8)); gained = nil }
            }
            guard let plan else { return }
            // A small moment when you reach a target (only when it's crossed, not every time).
            if old.protein < plan.protein && new.protein >= plan.protein { celebrate(String(localized: "Protein target hit")) }
            else if old.kcal < plan.kcal * 0.95 && new.kcal >= plan.kcal * 0.95 && new.kcal <= plan.kcal * 1.05 { celebrate(String(localized: "Calories on target")) }
        }
        .sensoryFeedback(.success, trigger: cheer) { _, n in n != nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAction(named: Text("How your target works")) { explain = true }
        .sheet(isPresented: $explain) { TargetExplainer() }
    }

    @State private var cheer: String?
    @State private var explain = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var gained: Double?
    @State private var rise = false
    @State private var pulse = false
    private func celebrate(_ text: String) {
        Sounds.play(.chime)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { cheer = text }
        Task { try? await Task.sleep(for: .seconds(2.5)); withAnimation { cheer = nil } }
    }
    private var accessibilityText: Text {
        guard let plan else { return Text("\(Fmt.kcal(totals.kcal)) calories eaten") }
        let left = plan.kcal - totals.kcal
        return Text(left >= 0 ? "\(Fmt.kcal(left)) calories left of \(Fmt.kcal(plan.kcal))" : "\(Fmt.kcal(-left)) calories over \(Fmt.kcal(plan.kcal))")
            + Text(". ") + Text("Protein \(Fmt.grams(totals.protein)) of \(Fmt.grams(plan.protein)) grams, carbs \(Fmt.grams(totals.carbs)) of \(Fmt.grams(plan.carbs)), fat \(Fmt.grams(totals.fat)) of \(Fmt.grams(plan.fat)).")
    }
}

/// The second page: the vitamins and minerals people most often run low on, for this day. Tap for all of them.
struct MicrosCard: View {
    @Environment(Store.self) private var store
    let day: String
    var open: (NutrientRoute) -> Void = { _ in }
    @State private var data: NutrientData?
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Vitamins & minerals").font(Brand.display(18, .bold))
                Spacer()
                Button("Edit") { picking = true }
                    .font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.ink2).buttonStyle(.plain)
                    .padding(.trailing, 6)
                Button { open(.all) } label: {
                    HStack(spacing: 2) { Text("All"); Image(systemName: "chevron.right").font(.brand(.caption, .bold)) }
                        .font(.brand(.subheadline, .semibold)).foregroundStyle(Brand.green)
                }
                .buttonStyle(.plain)
            }
            if let d = data, d.items > 0 {
                let rows = Highlights.keys(store).compactMap { k in d.rows.first { $0.key == k } }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 9) {
                    ForEach(rows, id: \.key) { r in
                        // tap one: the foods it came from (and foods high in it)
                        Button { open(.one(r.key)) } label: { cell(r).contentShape(Rectangle()) }.buttonStyle(.plain)
                    }
                }
            } else {
                Spacer()
                Text("Log some food to see your vitamins and minerals.").font(.brand(.subheadline)).foregroundStyle(Brand.ink2).frame(maxWidth: .infinity)
                Spacer()
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .task(id: "\(day)|\(store.version)|\(store.foodsReady)") { data = await store.engineRef.nutrients(day) }
        .sheet(isPresented: $picking) { HighlightPicker() }
    }

    private func cell(_ r: NutrientData.Row) -> some View {
        let target = r.goal ?? r.hi ?? 0
        let pct = target > 0 ? r.v / target : 0
        let color = TargetColor.of(r.v, goal: r.goal, hi: r.hi)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(r.label).font(.brand(.caption, .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int((pct * 100).rounded()))%").font(.brand(.caption, .bold)).monospacedDigit().foregroundStyle(color)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Brand.card2)
                    // on the way to the minimum: a lighter green; reached: full green; over the maximum: red
                    Capsule().fill(color == Brand.ink2 && r.goal != nil ? Brand.green.opacity(0.5) : color).frame(width: g.size.width * min(1, pct))
                }
            }
            .frame(height: 5)
        }
        .opacity(r.cov < 0.5 && r.v > 0 ? 0.55 : 1)
    }
}

struct MacroBar: View {
    @Environment(Store.self) private var store
    let label: LocalizedStringKey
    let value: Double
    let target: Double
    let color: Color
    var key: String? = nil   // p, c or f: to check your own maximum (Targets)
    private var overMax: Bool { key.flatMap { store.macroMax($0) }.map { value > $0 } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label).font(.brand(.caption, .semibold)).foregroundStyle(Brand.ink2)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Fmt.grams(value)).font(Brand.num(22, .semibold)).monospacedDigit().contentTransition(.numericText())
                    .foregroundStyle(overMax ? Brand.danger : Brand.ink)
                Text("/ \(Fmt.grams(target)) g").font(.brand(.caption2)).foregroundStyle(Brand.ink2)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Brand.card2)
                    Capsule().fill(overMax ? Brand.danger : value > target * 1.1 ? Brand.over : color)
                        .frame(width: g.size.width * min(1, value / max(target, 1)))
                }
            }
            .frame(height: 5)
            .animation(.spring(response: 0.6, dampingFraction: 0.85), value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(overMax ? Text("\(Fmt.grams(value)) of \(Fmt.grams(target)) grams, over your maximum") : Text("\(Fmt.grams(value)) of \(Fmt.grams(target)) grams"))
    }
}

// MARK: - Weight and water tiles

struct WeightTile: View {
    let entry: WeighIn?
    let unit: String
    var recent: [Double] = []
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Weight", systemImage: "scalemass.fill").font(.brand(.footnote, .semibold)).foregroundStyle(Brand.green)
                if let entry {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Fmt.weight(entry.kg, unit: unit)).font(Brand.num(28, .semibold)).monospacedDigit()
                        Text(LocalizedStringKey(unit)).font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
                    }
                    if entry.excluded { Text("Excluded").font(.brand(.caption)).foregroundStyle(Brand.ink2) }
                } else {
                    Text("Log").font(Brand.display(22, .bold)).foregroundStyle(Brand.green)
                }
                Spacer(minLength: 0)
                Sparkline(values: recent).frame(height: 14)
            }
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .padding(12)
            .background(Brand.card, in: .rect(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
    }
}

/// Your last couple of weeks of weigh-ins as a tiny line, ending on today's point.
struct Sparkline: View {
    let values: [Double]
    var body: some View {
        GeometryReader { g in
            if values.count >= 2, let lo = values.min(), let hi = values.max() {
                let span = max(hi - lo, 0.4), w = g.size.width, h = g.size.height
                let pts = values.enumerated().map { i, v in CGPoint(x: w * CGFloat(i) / CGFloat(values.count - 1), y: h - h * CGFloat((v - lo) / span)) }
                Path { p in p.addLines(pts) }
                    .stroke(Brand.green.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                Circle().fill(Brand.amber).frame(width: 7, height: 7).position(pts.last!)
            }
        }
    }
}

struct WaterTile: View {
    let ml: Double
    let goal: Double
    let add: () -> Void
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Water", systemImage: "drop.fill").font(.brand(.footnote, .semibold)).foregroundStyle(Brand.water)
                    Spacer()
                    Button("Add a glass of water", systemImage: "plus", action: add)
                        .labelStyle(.iconOnly).symbolEffect(.bounce, value: ml).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Fmt.ml(ml)).font(Brand.num(28, .semibold)).contentTransition(.numericText()).monospacedDigit()
                    Text("of \(Fmt.ml(goal))").font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Brand.card2)
                        Capsule().fill(Brand.water).frame(width: g.size.width * min(1, ml / max(goal, 1)))
                    }
                }
                .frame(height: 6)
                .animation(.spring(response: 0.5, dampingFraction: 0.75), value: ml)
        }
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .padding(12)
        .background(Brand.card, in: .rect(cornerRadius: Radius.card))
        .contentShape(.rect(cornerRadius: Radius.card))
        .onTapGesture(perform: open) // the tile opens Water; its + adds a glass (a button inside a button would swallow taps)
        .accessibilityAddTraits(.isButton)
        .sensoryFeedback(.increase, trigger: ml)
    }
}

// MARK: - Undo

/// After a change, a small glass banner offers Undo for a few seconds (like Mail's "Undo Send").
struct UndoBanner: View {
    @Environment(Store.self) private var store

    var body: some View {
        if let label = store.undoLabel {
            HStack {
                Text(label).font(.brand(.subheadline, .medium)).lineLimit(1)
                Spacer()
                Button("Undo") { withAnimation { store.undo() } }.fontWeight(.semibold)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 16).padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: label) {
                try? await Task.sleep(for: .seconds(5))
                withAnimation { store.clearUndo() }
            }
        }
    }
}

/// Today, before anything's logged: a small sunrise and a nudge, instead of a page of empty meals.
struct FreshDay: View {
    let add: () -> Void
    var body: some View {
        Button(action: add) {
            HStack(spacing: 14) {
                EmptyArtView(art: .sunrise).scaleEffect(0.8).frame(width: 84, height: 68)
                VStack(alignment: .leading, spacing: 3) {
                    Text(greeting).font(Brand.display(18, .bold)).foregroundStyle(Brand.ink)
                    Text("Nothing logged yet. Tap to add your first food.").font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Add food"))
    }
    private var greeting: LocalizedStringKey {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "A fresh morning" : h < 18 ? "A fresh afternoon" : "A fresh evening"
    }
}

/// Planned foods from an earlier day that were never ticked: did you eat them? Shown once a day on today's Diary,
/// so past days don't quietly count less than you ate.
struct LeftoverCard: View {
    @Environment(Store.self) private var store
    let day: String
    let items: [FoodItem]
    /// Closed: true to go and look at that day.
    let done: (_ review: Bool) -> Void

    private var when: String {
        day == Day.add(Day.today, -1) ? String(localized: "yesterday") : Day.date(day).formatted(.dateTime.weekday(.wide))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: "checklist").font(.title3).foregroundStyle(Brand.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(items.count == 1 ? String(localized: "1 food from \(when) is still planned") : String(localized: "\(items.count) foods from \(when) are still planned"))
                        .font(.brand(.headline))
                    Text(items.prefix(3).map(\.displayName).joined(separator: ", ") + (items.count > 3 ? "…" : ""))
                        .font(.brand(.subheadline)).foregroundStyle(Brand.ink2).lineLimit(2)
                }
                Spacer(minLength: 0)
                Button { withAnimation { done(false) } } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Brand.ink2).frame(width: 28, height: 28)
                }
                .buttonStyle(.plain).accessibilityLabel(Text("Not now"))
            }
            HStack(spacing: 8) {
                Button("I ate them") { withAnimation { store.markEaten(ids: Set(items.map(\.id)), on: day); done(false) } }
                    .buttonStyle(.glassProminent).tint(Brand.green)
                Button("I didn't") { withAnimation { store.removePlanned(on: day); done(false) } }
                    .buttonStyle(.glass)
                Button("Review") { done(true) }
                    .buttonStyle(.glass)
            }
            .font(.brand(.subheadline, .semibold))
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("leftover-card")
    }
}
