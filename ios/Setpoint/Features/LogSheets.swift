import SwiftUI

/// One of your foods or recipes into the diary, from its list in Foods: the same amount screen Add food opens, for
/// today and the meal it's time for (both can be changed there, and Plan adds it unticked).
struct LogFoodSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let foodID: String
    let added: () -> Void
    var body: some View {
        NavigationStack {
            FoodAmountView(foodID: foodID, meal: FoodsHighInView.mealNow(store), day: Day.today, done: { added(); dismiss() })
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// One of your saved meals into the diary, from Foods › Meals: which meal and which day, then Add (tomorrow gets it as
/// planned food, ticked off as you eat).
struct LogMealSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let mealID: String
    let name: String
    let added: (String) -> Void
    @State private var meal = ""
    @State private var day = Day.today
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Meal", selection: $meal) { ForEach(store.meals) { Text($0.name).tag($0.key) } }
                    Picker("Day", selection: $day) {
                        Text("Today").tag(Day.today)
                        Text("Tomorrow").tag(Day.add(Day.today, 1))
                    }
                    .pickerStyle(.segmented)
                }
            }
            .brandList()
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { Task { await add() } }.disabled(busy || meal.isEmpty).buttonStyle(.glassProminent).tint(Brand.green)
                }
            }
            .onAppear { if meal.isEmpty { meal = FoodsHighInView.mealNow(store) } }
        }
        .presentationDetents([.medium])
    }

    private func add() async {
        busy = true
        let items = await store.engineRef.logMeal(mealID, meal: meal)
        busy = false
        guard !items.isEmpty else { return }
        store.add(items, to: day, label: String(localized: "Added \(name)"), planned: day > Day.today)
        dismiss()
        added(day)
    }
}

/// "Added to today", or the day it went on.
func addedText(_ day: String) -> Text {
    day == Day.today ? Text("Added to today") : Text("Added to \(Day.date(day).formatted(.dateTime.weekday(.wide).month().day()))")
}
