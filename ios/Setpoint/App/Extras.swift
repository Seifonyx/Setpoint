import SwiftUI
import UserNotifications
import LocalAuthentication

/// Settings that belong to this iPhone (not synced): reminders, Face ID lock, haptics.
enum DeviceSettings {
    static let haptics = "haptics"
    static let lock = "faceIDLock"
    static let weighReminder = "remindWeigh"
    static let weighTime = "remindWeighTime"   // minutes after midnight
    static let foodReminder = "remindFood"
    static let foodTime = "remindFoodTime"
    static let weekReady = "remindWeek"        // "Your week is ready" at the start of each week (on unless turned off)
}

/// Local reminders (they work with a free Apple ID; nothing goes through a server).
enum Reminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
    /// Schedules the next week of reminders from the saved settings. Today's is skipped when it's already done
    /// (food logged, or weighed in), so you're only reminded when you need it.
    @MainActor static func update(_ store: Store? = nil) {
        let store = store ?? Store.shared
        let c = UNUserNotificationCenter.current(), d = UserDefaults.standard
        c.removeAllPendingNotificationRequests()
        let weighOn = d.bool(forKey: DeviceSettings.weighReminder), foodOn = d.bool(forKey: DeviceSettings.foodReminder)
        let wm = d.object(forKey: DeviceSettings.weighTime) as? Int ?? 7 * 60 + 30, fm = d.object(forKey: DeviceSettings.foodTime) as? Int ?? 20 * 60 + 30
        for i in 0..<7 {
            let day = Day.add(Day.today, i)
            if weighOn && !(i == 0 && store.entry(day) != nil) {
                add("weigh-\(day)", day: day, minutes: wm, title: String(localized: "Time to weigh in"), body: String(localized: "Step on the scale before you eat or drink, and log it in Setpoint."))
            }
            if foodOn && !(i == 0 && store.eaten(day).count >= 2) {
                add("food-\(day)", day: day, minutes: fm, title: String(localized: "Log today's food"), body: String(localized: "A quick check that today's meals are in your diary."))
            }
        }
        // the start of next week: your weekly check-in is ready
        if d.object(forKey: DeviceSettings.weekReady) as? Bool ?? true, store.entries.count >= 3 {
            let ws = Int(store.root["settings"]?["weekStart"]?.number ?? 5)
            let wd = Calendar.current.component(.weekday, from: Date()) - 1
            let next = Day.add(Day.today, (ws - wd + 7) % 7 == 0 ? 7 : (ws - wd + 7) % 7)
            add("week-\(next)", day: next, minutes: 9 * 60, title: String(localized: "Your week is ready"),
                body: String(localized: "See how last week went, and what changed in your plan."))
        }
    }
    private static func add(_ id: String, day: String, minutes: Int, title: String, body: String) {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Day.date(day))
        comps.hour = minutes / 60; comps.minute = minutes % 60
        guard let when = Calendar.current.date(from: comps), when > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }
}

/// Face ID lock: covers the app when it goes to the background, and asks for Face ID (or the passcode) to open it.
struct LockCover: ViewModifier {
    @AppStorage(DeviceSettings.lock) private var lockOn = false
    @Environment(\.scenePhase) private var phase
    @State private var locked = UserDefaults.standard.bool(forKey: DeviceSettings.lock)
    @State private var trying = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if locked || (lockOn && phase != .active) {
                    ZStack {
                        Rectangle().fill(.background).ignoresSafeArea()
                        VStack(spacing: 18) {
                            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.secondary)
                            Text("Setpoint is locked").font(.brand(.title3, .semibold))
                            if locked { Button("Unlock", systemImage: "faceid") { unlock() }.buttonStyle(.glassProminent).tint(Brand.green).controlSize(.large) }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .onChange(of: phase) { _, p in
                if p == .background && lockOn { locked = true }
                if p == .active && locked { unlock() }
            }
            .task { if locked { unlock() } }
    }
    private func unlock() {
        guard locked, !trying else { return }
        trying = true
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { locked = false; trying = false; return }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Unlock Setpoint")) { ok, _ in
            Task { @MainActor in
                if ok { withAnimation { locked = false } }
                trying = false
            }
        }
    }
}

/// Settings for this iPhone.
struct DeviceSettingsView: View {
    @Environment(Store.self) private var store
    @AppStorage(DeviceSettings.haptics) private var haptics = true
    @AppStorage(Sounds.key) private var sounds = false
    @AppStorage(DeviceSettings.lock) private var lock = false
    @AppStorage(DeviceSettings.weighReminder) private var weigh = false
    @AppStorage(DeviceSettings.weighTime) private var weighTime = 7 * 60 + 30
    @AppStorage(DeviceSettings.foodReminder) private var foodOn = false
    @AppStorage(DeviceSettings.foodTime) private var foodTime = 20 * 60 + 30
    @AppStorage(DeviceSettings.weekReady) private var weekReady = true
    @AppStorage(WidgetBridge.liveKey) private var live = false
    @AppStorage("mealsSeparate") private var mealsSeparate = false
    @State private var denied = false
    @State private var confirmErase = false
    @AppStorage(Health.writeKey) private var healthWrite = false
    @State private var ramadan = UserDefaults.standard.string(forKey: "open") == "ramadan" // build-server screenshots (with -tab you -open settings… see ios.yml)
    @State private var healthBusy = false
    @State private var healthNote: String?

    var body: some View {
        Form {
            Section {
                Picker(selection: Binding(get: { store.unit }, set: { store.setSetting("unit", .string($0)) })) {
                    Text("kg").tag("kg"); Text("lb").tag("lb")
                } label: { TileLabel("Weight unit", "scalemass.fill", Brand.blue) }
                Picker(selection: Binding(get: { Int(store.root["settings"]?.object?["weekStart"]?.number ?? 5) },
                                          set: { store.setSetting("weekStart", .number(Double($0))) })) {
                    ForEach(0..<7, id: \.self) { i in Text(Calendar.current.weekdaySymbols[i]).tag(i) }
                } label: { TileLabel("Week starts on", "calendar", Brand.water) }
                NavigationLink { MealsEditor() } label: { TileLabel("Diary sections", "list.bullet", Brand.amber) }
                Button { ramadan = true } label: {
                    LabeledContent { Text(store.ramadanOn ? String(localized: "On") : String(localized: "Off")).foregroundStyle(.secondary) } label: { TileLabel("Ramadan mode", "moon.stars.fill", Brand.green) }
                }.tint(.primary)
                Toggle(isOn: Binding(get: { store.root["settings"]?.object?["trackCalories"]?.bool ?? true },
                                     set: { store.setSetting("trackCalories", .bool($0)) })) { TileLabel("Track calories", "flame.fill", Brand.protein) }
            } header: { Text("Your diary") } footer: { Text("These sync with your account.") }

            Section {
                Toggle(isOn: $mealsSeparate) { TileLabel("Log meals as separate foods", "square.split.2x2", Brand.amber) }
            } footer: {
                Text(mealsSeparate ? "A meal goes into your diary as each of its foods, to change one by one." : "A meal goes into your diary as one entry. Tap it to see and change what's in it.")
            }

            Section {
                Toggle(isOn: $weigh) { TileLabel("Weigh-in reminder", "scalemass.fill", Brand.blue) }
                if weigh { DatePicker("Time", selection: time($weighTime), displayedComponents: .hourAndMinute) }
                Toggle(isOn: $foodOn) { TileLabel("Food log reminder", "fork.knife", Brand.amber) }
                if foodOn { DatePicker("Time", selection: time($foodTime), displayedComponents: .hourAndMinute) }
                Toggle(isOn: $weekReady) { TileLabel("Your week is ready", "calendar.badge.clock", Brand.green) }
            } header: { Text("Reminders") } footer: {
                if denied { Text("Notifications are off for Setpoint. Turn them on in the Settings app.").foregroundStyle(Brand.danger) }
            }
            if Health.allowed { Section {
                Button {
                    healthBusy = true
                    Task {
                        switch await Health.sync(store) {
                        case .imported(let w, let st):
                            healthNote = String(localized: "Imported \(w) weigh-ins.") + (st.map { " " + String(localized: "Average steps: \($0).") } ?? "")
                        case .unavailable(let why): healthNote = why
                        }
                        healthBusy = false
                    }
                } label: {
                    HStack { TileLabel("Import from Apple Health", "heart.fill", Brand.danger); Spacer(); if healthBusy { ProgressView() } }
                }
                .disabled(healthBusy)
                Toggle(isOn: Binding(get: { healthWrite }, set: { on in
                    guard on else { healthWrite = false; return }
                    Task {
                        if let why = await Health.enableWriting() { healthNote = why; healthWrite = false }
                        else { healthWrite = true; healthNote = String(localized: "New and changed weigh-ins are saved to Apple Health.") }
                    }
                })) { TileLabel("Save weigh-ins to Apple Health", "heart.text.square.fill", Brand.danger) }
            } header: { Text("Apple Health") } footer: {
                Text(healthNote ?? String(localized: "Weigh-ins from your smart scale, and your average steps."))
            } }
            Section {
                Toggle(isOn: $live) { TileLabel("Calories on the Lock Screen", "lock.iphone", Brand.ink2) }
            } header: { Text("Lock Screen") } footer: { Text("Today's calories left, on the Lock Screen and in the Dynamic Island.") }
            Section {
                Toggle(isOn: $lock) { TileLabel("Lock with Face ID", "faceid", Brand.green) }
                Toggle(isOn: $haptics) { TileLabel("Haptics", "iphone.radiowaves.left.and.right", Brand.blue) }
                Toggle(isOn: $sounds) { TileLabel("Sounds", "speaker.wave.2.fill", Brand.protein) }
            } header: { Text("This iPhone") } footer: { Text("These are for this iPhone only.") }
            Section {
                Button(role: .destructive) { confirmErase = true } label: { TileLabel("Erase all data on this iPhone", "trash.fill", Brand.danger).foregroundStyle(Brand.danger) }
                    .confirmationDialog("Erase everything on this iPhone?", isPresented: $confirmErase, titleVisibility: .visible) {
                        Button("Erase", role: .destructive) { Account.shared.signOut(); store.eraseAll() }
                    } message: { Text("Your weigh-ins, food log and settings on this iPhone are deleted. If you're signed in, you're signed out first, so your account keeps its copy.") }
            }
            Section {
                Link(destination: URL(string: UIApplication.openSettingsURLString)!) { TileLabel("Language", "globe", Brand.water) }
            } header: { Text("Language") } footer: { Text("Choose English or العربية for Setpoint in the Settings app.") }
            Section {
                NavigationLink { TabBarCheckView() } label: { TileLabel("Tab bar check", "checkmark.seal", Brand.ink2) }
                    .accessibilityIdentifier("tabbar-check")
            }
        }
        .brandList()
        .navigationTitle("Settings")
        .sheet(isPresented: $ramadan) { RamadanSheet() }
        .onChange(of: weigh) { _, on in changed(on) }
        .onChange(of: foodOn) { _, on in changed(on) }
        .onChange(of: weekReady) { _, on in changed(on) }
        .onChange(of: weighTime) { Reminders.update() }
        .onChange(of: foodTime) { Reminders.update() }
        .onChange(of: live) { WidgetBridge.publish(store) }
    }

    private func changed(_ on: Bool) {
        Task {
            if on, !(await Reminders.requestPermission()) { denied = true; weigh = false; foodOn = false }
            Reminders.update()
        }
    }
    private func time(_ m: Binding<Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: m.wrappedValue / 60, minute: m.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); m.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
    }
}


/// Settings › Tab bar check: what this iPhone counted, frame by frame, about the tab bar and its green + since the
/// app opened (or since Start again). All zeros means none of the glitches happened here.
struct TabBarCheckView: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let c = TabBarCheck.self
            let clean = c.missing + c.outOfPlace + c.covered + c.bounces == 0
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: clean ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.title2).foregroundStyle(clean ? Brand.green : Brand.amber)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(clean ? "No glitches" : "Something glitched").font(.brand(.headline))
                            Text("\(c.frames.formatted(.number)) frames watched since \(c.since.formatted(date: .omitted, time: .shortened))")
                                .font(.brand(.subheadline)).foregroundStyle(Brand.ink2)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("check-result")
                }
                Section {
                    row("+ missing", c.missing, "check-missing")
                    row("+ away from the bar", c.outOfPlace, "check-place")
                    row("+ covered", c.covered, "check-covered")
                    row("Bar shrinking and growing back", c.bounces, "check-bounces")
                } header: { Text("Frames or times") } footer: {
                    if let l = c.last { Text("Last one at \(l.formatted(date: .omitted, time: .standard)).") }
                }
                Section {
                    row("Bar changed size", c.resizes, "check-resizes")
                    row("Odd glass places skipped", c.ignored, "check-ignored")
                } footer: { Text("For reference: these happen normally.") }
                Section { Button("Start again") { TabBarCheck.reset() }.accessibilityIdentifier("check-reset") }
            }
            .brandList()
        }
        .navigationTitle("Tab bar check")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ title: LocalizedStringKey, _ n: Int, _ id: String) -> some View {
        LabeledContent(title) {
            Text(n.formatted(.number)).monospacedDigit().foregroundStyle(n == 0 ? Brand.ink2 : Brand.danger)
        }
        .accessibilityIdentifier(id)
        .accessibilityValue(Text(verbatim: String(n)))
    }
}
