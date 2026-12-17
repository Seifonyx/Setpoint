import XCTest

// The Diary, on demo data. Each class is one test (UITest.swift says why); keep each under about a minute.

/// Press, hold and drag inside a meal: banana above oats in Breakfast.
final class DragReorder: UITest {
    @MainActor func test() { checks {
        guard let app = diaryForDragging() else { return }
        shot(app, "drag-0-start")
        // the very first drag after launch sometimes doesn't start (the list is still settling): one more try (each try
        // presses twice already; three tries ran past the 2 minutes a test has on the build server)
        // (the upper part of oats on screen: its top can sit under the bar)
        if !drag(spot("food-b0"), to: spot("food-a0"), dy: 0.4) { note("drag didn't start, trying again"); sleep(1); drag(spot("food-b0"), to: spot("food-a0"), dy: 0.4) }
        shot(app, "drag-1-reorder")
        let l = look(app), banana = l.y("food-b0"), oats = l.y("food-a0")
        check(banana >= 0 && banana < oats, "dragging banana above oats in Breakfast", "banana \(banana) oats \(oats)")
        app.terminate()
    } }
}

/// Into another meal, between its foods: oats just above the chicken in Lunch.
final class DragIntoLunch: UITest {
    @MainActor func test() { checks {
        guard let app = diaryForDragging() else { return }
        drag(spot("food-a0"), to: spot("food-c0"), dy: 0.15)
        shot(app, "drag-2-into-lunch")
        let l = look(app), oats = l.y("food-a0"), lunch = l.y("meal-lunch")
        check(lunch >= 0 && oats > lunch, "dragging oats into Lunch puts it below Lunch's name", "oats \(oats) lunch \(lunch)")
        app.terminate()
    } }
}

/// Into an empty meal: banana just below Dinner's name.
final class DragIntoEmptyMeal: UITest {
    @MainActor func test() { checks {
        guard let app = diaryForDragging() else { return }
        check(look(app).frame("meal-dinner") != nil, "Dinner's name shows")
        drag(spot("food-b0"), to: spot("meal-dinner"), dy: 1.0)
        var l = look(app)
        if !(l.y("food-b0") > l.y("meal-dinner")) {
            note("not below Dinner yet: dropped on its name once more"); drag(spot("food-b0"), to: spot("meal-dinner"), dy: 0.5); l = look(app)
        }
        shot(app, "drag-3-into-dinner")
        let banana = l.y("food-b0"), dinner = l.y("meal-dinner"), snacks = l.y("meal-snacks")
        check(banana > dinner && (snacks < 0 || banana < snacks), "dragging banana into the empty Dinner", "banana \(banana) dinner \(dinner) snacks \(snacks)")
        app.terminate()
    } }
}

/// Picking up a meal's name moves nothing.
final class DragMealName: UITest {
    @MainActor func test() { checks {
        guard let app = diaryForDragging() else { return }
        let l = look(app)
        check(l.y("meal-dinner") > 0 && l.y("meal-lunch") > 0, "Lunch's and Dinner's names are on screen", "dinner \(l.y("meal-dinner")) lunch \(l.y("meal-lunch"))")
        guard let dinner = l.frame("meal-dinner"), let lunch = l.frame("meal-lunch") else { return }
        // one press and drag, straight onto Lunch's name (the drag helper presses again when nothing moves, and a meal's
        // name never moves, so it took two minutes)
        point(app, dinner).press(forDuration: 0.8, thenDragTo: point(app, lunch), withVelocity: .slow, thenHoldForDuration: 0.5)
        settle(1)
        shot(app, "drag-5-header-dragged")
        let after = look(app), d = after.y("meal-dinner"), u = after.y("meal-lunch")
        check(u >= 0 && d > u, "Dinner's name stays below Lunch after dragging it", "dinner \(d) lunch \(u)")
        app.terminate()
    } }
}

/// The crashes once reported: dropping a food into a folded meal (Snacks), and below the last card.
final class DropIntoFoldedMeal: UITest {
    @MainActor func test() { checks {
        guard let app = diaryForDragging(["-closedMeals", "snacks"]) else { return }
        check(look(app).frame("meal-snacks") != nil, "folded Snacks shows its name")
        drag(spot("food-b0"), to: spot("meal-snacks"), dy: 0.5); sleep(1)
        shot(app, "crash-1-folded-snacks")
        check(running, "the app keeps running after dropping into folded Snacks")
        let rice = look(app).frame("food-d0") != nil
        check(rice, "rice is on screen for the second drop")
        guard rice else { return }
        drag(spot("food-d0"), to: spot("meal-snacks"), dy: 2.5); sleep(1) // below the last card
        shot(app, "crash-2-below-last")
        check(running, "the app keeps running after dropping below the last card")
        app.terminate()
    } }
}

/// Ticking off a planned food.
final class TickPlanned: UITest {
    @MainActor func test() { checks {
        let t = launch(["-tab", "diary"])
        // found by what VoiceOver says (the row's own test name covers the circle's)
        let tick = t.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mark Protein bar'")).firstMatch
        _ = tick.waitForExistence(timeout: 15)
        // it sits further down the Diary: scroll until it's on screen (how far one swipe goes varies)
        for _ in 0..<3 where !(tick.exists && tick.isHittable) { t.swipeUp(velocity: .slow); sleep(1) }
        check(tick.exists && tick.isHittable, "the planned protein bar has a tick circle")
        guard tick.exists && tick.isHittable else { shot(t, "tick-missing"); return }
        shot(t, "tick-0-planned")
        let id = String(tick.identifier.dropFirst("tick-".count)) // read before ticking: then the circle is gone
        tick.tap(); _ = tick.waitForNonExistence(timeout: 3)
        let ticked = !t.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mark Protein bar'")).firstMatch.exists
        check(ticked && running, "ticking it off marks it eaten", "app running \(running)")
        shot(t, "tick-1-eaten")
        // planned again (⋯ › Select › Plan): the circle is back and empty, not still ticked
        let more = el(t, "diary-more")
        guard !id.isEmpty, more.exists else { check(false, "the Diary's ⋯ menu is there to plan it again"); return }
        more.tap()
        let select = t.buttons["Select"].firstMatch
        _ = select.waitForExistence(timeout: 8); select.tap()
        let row = el(t, "food-" + id)
        _ = row.waitForExistence(timeout: 4)
        // Select starts at the top of the Diary: scroll the protein bar up clear of the bottom bars
        for _ in 0..<4 where !(row.exists && row.isHittable && row.frame.midY < t.frame.height * 0.65) { t.swipeUp(velocity: .slow) }
        if row.exists { row.tap() }
        let plan = el(t, "select-plan")
        if plan.waitForExistence(timeout: 4) { plan.tap() }
        let again = t.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mark Protein bar'")).firstMatch
        check(again.waitForExistence(timeout: 6), "planning it again brings its tick circle back")
        check(again.exists && !again.isSelected, "and the circle is empty, not still ticked")
        shot(t, "tick-2-planned-again")
        t.terminate()
    } }
}

/// ⋯ › Select › Plan puts an eaten food back to planned.
final class SelectPlan: UITest {
    @MainActor func test() { checks {
        let d = launch(["-tab", "diary"])
        let more = el(d, "diary-more")
        check(more.waitForExistence(timeout: 15), "the Diary has its ⋯ menu")
        guard more.exists else { return }
        more.tap() // (menus took up to 8 s to show on the build server: wait for it, not a fixed pause)
        let select = d.buttons["Select"].firstMatch
        _ = select.waitForExistence(timeout: 8); select.tap(); settle(0.5)
        d.swipeUp(velocity: .slow); settle(0.5)
        el(d, "food-a0").tap(); settle(0.5)
        let plan = el(d, "select-plan")
        check(plan.exists, "Select offers Plan for an eaten food")
        guard plan.exists else { return }
        plan.tap()
        let said = d.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Planned 1'")).firstMatch.waitForExistence(timeout: 4)
        shot(d, "select-plan")
        check(said, "the undo message says it was planned")
        d.terminate()
    } }
}

/// ⋯ › Save as a day keeps the day; in Foods › Saved days, swiping it right puts it on today.
final class SaveDay: UITest {
    @MainActor func test() { checks {
        let d = launch(["-tab", "diary"])
        let more = el(d, "diary-more")
        check(more.waitForExistence(timeout: 15), "the Diary has its ⋯ menu")
        guard more.exists else { return }
        more.tap()
        let saveDay = d.buttons["Save as a day"].firstMatch
        _ = saveDay.waitForExistence(timeout: 8); saveDay.tap()
        let field = d.alerts.textFields.firstMatch
        if field.waitForExistence(timeout: 4) { field.tap(); field.typeText("Gym day") }
        d.alerts.buttons["Save"].firstMatch.tap()
        check(el(d, "saved-day-note").waitForExistence(timeout: 5), "saving says it's kept")
        shot(d, "save-day")
        tab(d, "Foods").tap()
        let savedDays = d.staticTexts["Saved days"].firstMatch
        _ = savedDays.waitForExistence(timeout: 6); savedDays.tap()
        let gym = d.staticTexts["Gym day"].firstMatch
        check(gym.waitForExistence(timeout: 6), "Gym day is in Saved days")
        if gym.exists { gym.swipeRight() }
        let add = d.buttons["Add to today"].firstMatch
        if add.waitForExistence(timeout: 5) { add.tap() }
        check(el(d, "added-note").waitForExistence(timeout: 5), "swiping it right adds it to today")
        shot(d, "saved-day-added")
        d.terminate()
    } }
}

/// ⋯ › Select: tick two foods and delete them together.
final class SelectDelete: UITest {
    @MainActor func test() { checks {
        let s = launch(["-tab", "diary"])
        let more = el(s, "diary-more")
        check(more.waitForExistence(timeout: 15), "the Diary has its ⋯ menu")
        guard more.exists else { return }
        more.tap() // (menus took up to 8 s to show on the build server: wait for it, not a fixed pause)
        let select = s.buttons["Select"].firstMatch
        _ = select.waitForExistence(timeout: 8); select.tap(); settle(0.5)
        s.swipeUp(velocity: .slow); settle(0.5) // breakfast clear of the Select bar
        el(s, "food-a0").tap(); el(s, "food-b0").tap(); settle(1)
        check(s.staticTexts["2 selected"].firstMatch.exists || s.navigationBars["2 selected"].firstMatch.exists, "the title says 2 selected")
        shot(s, "select-diary")
        el(s, "select-delete").tap()
        // the undo message shows for 5 seconds: look for it first, then for the rows
        check(s.staticTexts["Removed 2 foods"].firstMatch.waitForExistence(timeout: 4), "the undo message says Removed 2 foods")
        shot(s, "select-deleted")
        check(!el(s, "food-a0").exists && !el(s, "food-b0").exists, "oats and banana are gone")
        s.terminate()
    } }
}

/// ⋯ › Refeed day (the demo plan is losing weight, so it's offered): the date line says so.
final class RefeedDay: UITest {
    @MainActor func test() { checks {
        let s = launch(["-tab", "diary"])
        let more = el(s, "diary-more")
        check(more.waitForExistence(timeout: 15), "the Diary has its ⋯ menu")
        guard more.exists else { return }
        more.tap()
        let refeed = s.buttons["refeed-day"].firstMatch
        check(refeed.waitForExistence(timeout: 8), "⋯ offers Refeed day")
        guard refeed.exists else { shot(s, "diary-menu"); return }
        refeed.tap()
        check(s.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Refeed day'")).firstMatch.waitForExistence(timeout: 4), "the date line says Refeed day")
        shot(s, "refeed-day")
        s.terminate()
    } }
}

/// A logged meal (yesterday's Yogurt bowl): changing a food's amount updates the total (1 → 2 bananas once kept the old
/// total), and the Diary shows the new total after saving. (Adding a food is MealAddFood: together they ran past the 2
/// minutes a test has on a slow build-server Mac.)
final class MealAmountChange: UITest {
    @MainActor func test() { checks {
        let ml = launch(["-tab", "diary"])
        guard openYogurtBowl(ml) else { return }
        let old = label(el(ml, "detail-kcal")) ?? "", k0 = mealKcal(ml)
        let banana = el(ml, "meal-part-Banana")
        if banana.waitForExistence(timeout: 5) {
            banana.tap()
            let amount = el(ml, "part-amount")
            if amount.waitForExistence(timeout: 5) {
                amount.tap()
                amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "2")
                ml.buttons["Done"].firstMatch.tap()
                waitForChange(el(ml, "detail-kcal"), from: old, timeout: 5)
            }
        }
        let k1 = mealKcal(ml)
        // 1 → 2 medium bananas: about 105 more (the unit stays "medium"; it once jumped to "cup, mashed")
        check((k0 + 95...k0 + 115).contains(k1), "1 → 2 bananas raises the meal's total by about 105", "\(k0) → \(k1) kcal")
        shot(ml, "meal-adjust")
        ml.buttons["Save"].firstMatch.tap()
        _ = el(ml, "detail-kcal").waitForNonExistence(timeout: 5) // the meal closes, then the Diary row
        let shown = ml.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", String(k1))).firstMatch.waitForExistence(timeout: 5)
        check(shown && running, "the Diary shows the meal's new total after saving", "row: \(label(el(ml, "food-m1")) ?? "")")
        shot(ml, "meal-saved")
        ml.terminate()
    } }
}

/// The same meal: Add a food puts another food in, with its calories in the total.
final class MealAddFood: UITest {
    @MainActor func test() { checks {
        let ml = launch(["-tab", "diary"])
        guard openYogurtBowl(ml) else { return }
        let old = label(el(ml, "detail-kcal")) ?? "", k0 = mealKcal(ml)
        let add = el(ml, "meal-add-food")
        for _ in 0..<2 where !(add.exists && add.isHittable) { ml.swipeUp(velocity: .slow) }
        if add.exists && add.isHittable {
            add.tap()
            let search = el(ml, "add-search")
            check(search.waitForExistence(timeout: 5) && ml.buttons["Favorites"].exists, "Add a food is the Diary's Add food (its search and tabs)")
            if search.exists { search.tap(); search.typeText("apple") }
            let pick = el(ml, "pick-food")
            if pick.waitForExistence(timeout: 8) {
                chooseFood(ml, pick)
                waitForChange(el(ml, "detail-kcal"), from: old, timeout: 5)
            }
        }
        let k1 = mealKcal(ml)
        let parts = look(ml).items.filter { $0.id.hasPrefix("meal-part-") }.count
        check(parts >= 3 && k1 > k0, "Add a food puts a third food in and its calories in the total", "\(parts) foods, \(k0) → \(k1) kcal")
        check(!el(ml, "add-search").exists && !ml.keyboards.firstMatch.exists, "back on the meal, the picker's search box and keyboard are gone")
        shot(ml, "meal-add-food")
        ml.terminate()
    } }
}

extension UITest {
    /// Yesterday's Yogurt bowl (a meal logged as one entry), opened. False (and a failed check) if it never showed.
    @MainActor func openYogurtBowl(_ ml: XCUIApplication) -> Bool {
        let back = ml.buttons["Previous day"].firstMatch
        if back.waitForExistence(timeout: 15) { back.tap() }
        let bowl = el(ml, "food-m1")
        _ = bowl.waitForExistence(timeout: 5)
        for _ in 0..<3 where !(bowl.exists && bowl.isHittable) { ml.swipeUp(velocity: .slow) }
        check(bowl.exists && bowl.isHittable, "yesterday's Yogurt bowl is in the Diary")
        guard bowl.exists && bowl.isHittable else { shot(ml, "meal-missing"); return false }
        bowl.tap()
        _ = el(ml, "detail-kcal").waitForExistence(timeout: 8); settle(1)
        return true
    }
    /// The open meal's total calories.
    @MainActor func mealKcal(_ ml: XCUIApplication) -> Int { Int((label(el(ml, "detail-kcal")) ?? "").filter(\.isNumber)) ?? -1 }
}

/// Tapping the tab you're on goes back (the Diary to today, You to its main screen); the middle + opens Add food. Also
/// photographs the tab bar shrinking while you scroll.
final class TabsAndPlus: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "diary"])
        _ = app.buttons["Previous day"].firstMatch.waitForExistence(timeout: 15); settle(1)
        app.swipeUp(velocity: .slow); settle()
        shot(app, "bar-runtime-compact")
        app.swipeDown(velocity: .slow); app.swipeDown(velocity: .fast); settle()
        shot(app, "bar-runtime-full")
        app.buttons["Previous day"].firstMatch.tap(); settle(1)
        tab(app, "Diary").tap(); settle(1)
        check(app.navigationBars["Today"].firstMatch.exists || app.staticTexts["Today"].firstMatch.exists, "tapping Diary again on yesterday goes back to today")
        tab(app, "You").tap(); settle(1)
        let settings = app.buttons["Settings"].firstMatch
        check(settings.waitForExistence(timeout: 5), "You has a Settings row")
        if settings.exists {
            settings.tap(); settle(1)
            tab(app, "You").tap(); settle(1)
            check(settings.waitForExistence(timeout: 8) && settings.isHittable, "tapping You again goes back to its main screen")
            shot(app, "tab-retap-you")
        }
        // from Foods (Progress never goes idle, its animations keep running, so every query there waits a minute)
        tab(app, "Foods").tap(); settle(1)
        let plus = tab(app, "Add")
        check(plus.waitForExistence(timeout: 5), "the tab bar has its + button")
        guard plus.exists else { return }
        let mid = abs(plus.frame.midX - app.frame.midX) < 40
        plus.tap()
        let sheet = el(app, "add-voice").waitForExistence(timeout: 5)
        check(mid && sheet, "the middle + opens Add food from Foods", "in the middle \(mid)")
        shot(app, "tab-plus")
        app.terminate()
    } }
}

/// Swipe right on a food: its options; on a meal's name: the meal's options.
final class SwipeOptions: UITest {
    @MainActor func test() { checks {
        let sw = launch(["-tab", "diary"])
        let oats = el(sw, "food-a0")
        check(oats.waitForExistence(timeout: 15), "the Diary's demo foods show")
        guard oats.exists else { return }
        sw.swipeUp(velocity: .slow); settle(1)
        oats.swipeRight(); settle(1)
        shot(sw, "swipe-food")
        // the row's own More (the Diary's ⋯ in the top bar is called More too, and after the scroll it can be within
        // 60 pt of the row): the one nearest the row
        // (read from one look: asking each More where it is took a second or more each)
        let l = look(sw), row = CGFloat(l.y("food-a0"))
        let more = l.items.filter { $0.type == .button && $0.label == "More" && abs($0.frame.midY - row) < 60 }
            .min { abs($0.frame.midY - row) < abs($1.frame.midY - row) }
        check(more != nil, "swiping right on a food shows its More button")
        if let more {
            point(sw, more.frame).tap(); _ = sw.buttons["Copy"].firstMatch.waitForExistence(timeout: 8)
            let opts = ["Plan", "Repeat", "Edit a copy of food", "Copy", "Delete"].filter { sw.buttons[$0].firstMatch.exists }
            check(opts.count == 5, "a logged food's options: Plan, Repeat, Edit a copy of food, Copy, Delete", opts.joined(separator: ", "))
            shot(sw, "food-options")
            sw.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap(); settle() // close it (tap beside it)
        }
        let header = el(sw, "meal-lunch")
        if header.exists {
            header.swipeRight()
            check(sw.buttons["Lunch options"].firstMatch.waitForExistence(timeout: 8), "swiping right on Lunch's name shows Lunch options")
            shot(sw, "swipe-meal")
        } else { check(false, "Lunch's name is on screen") }
        sw.terminate()
    } }
}

/// Signing in carries the welcome dial into the Diary's dial (-open handoff acts out a sign-in after 1.5 s).
final class HandoffDial: UITest {
    @MainActor func test() { checks {
        let h = launch(["-open", "handoff"])
        let dial = el(h, "diary-dial")
        check(dial.waitForExistence(timeout: 15), "the Diary's dial shows after the sign-in")
        sleep(3)
        check(!el(h, "auth-submit").exists, "the sign-in card leaves")
        shot(h, "dial-handoff")
        h.terminate()
    } }
}
