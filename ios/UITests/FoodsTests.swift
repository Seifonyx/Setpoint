import XCTest

// The Foods tab and Plan › Someone else, on demo data. One test per class (UITest.swift says why).

/// Foods shows the Saved days card and the two tiles (Repeating, Plan my day). Plan my day opens from its tile, and
/// its Save day button keeps the day in Saved days.
final class FoodsCards: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "foods"])
        check(app.staticTexts["Saved days"].firstMatch.waitForExistence(timeout: 15), "Foods shows the Saved days card")
        app.swipeUp(velocity: .slow); settle(1)
        let tiles = el(app, "tile-repeating").exists && el(app, "tile-planner").exists
        check(tiles, "Foods shows the Repeating and Plan my day tiles")
        // each card and tile has one short line under its name, not a paragraph explaining it
        let short = ["Whole days to log again", "Fits your targets"].allSatisfy { app.staticTexts[$0].firstMatch.exists }
        let filler = ["Done for you", "Cook once", "Foods you often have together", "A whole day of food", "A balanced day"]
            .filter { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", $0)).firstMatch.exists }
        check(short && filler.isEmpty, "Foods' cards and tiles each have one short line", filler.joined(separator: ", "))
        shot(app, "foods-cards")
        guard tiles else { return }
        el(app, "tile-planner").tap()
        check(app.buttons["Add to diary"].firstMatch.waitForExistence(timeout: 15) && running, "Plan my day opens with Add to diary")
        shot(app, "planner-open")
        check(!app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'A starting point' OR label BEGINSWITH 'Leans towards'")).firstMatch.exists,
              "Plan my day has no explaining lines")
        let save = el(app, "planner-save")
        check(save.exists, "Plan my day has Save day beside Add to diary")
        guard save.exists else { return }
        // it turns on once the day is planned
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: save)], timeout: 10)
        save.tap()
        let name = app.alerts.textFields.firstMatch
        check(name.waitForExistence(timeout: 5), "Save day asks for a name")
        guard name.exists else { return }
        name.tap(); name.typeText("Planned day")
        app.alerts.buttons["Save"].firstMatch.tap()
        check(el(app, "planner-saved").waitForExistence(timeout: 5), "it says the day is saved to Saved days")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.swipeDown(velocity: .fast)
        let card = app.staticTexts["Saved days"].firstMatch
        if card.waitForExistence(timeout: 5) { card.tap() }
        check(app.staticTexts["Planned day"].firstMatch.waitForExistence(timeout: 6), "the planned day is listed in Saved days")
        check(!app.collectionViews.staticTexts.matching(NSPredicate(format: "label ==[c] 'Saved days'")).firstMatch.exists,
              "Saved days says its name once (the title, no header saying it again)")
        // Plan my day and back again, from the bottom of Foods: the app stays usable (it froze here once)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.swipeUp(velocity: .slow)
        if el(app, "tile-planner").waitForExistence(timeout: 5) { el(app, "tile-planner").tap() }
        check(el(app, "planner-save").waitForExistence(timeout: 10) && tab(app, "Diary").exists, "Plan my day keeps the tab bar")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tab(app, "Diary").tap()
        check(el(app, "food-a0").waitForExistence(timeout: 15), "after going back from Plan my day the app still answers")
        app.terminate()
    } }
}

/// Foods › Saved days works like Meals: the card's New day builds a day (a food in Breakfast, a name, Save) and it's
/// listed with its calories; its Log button puts it on a day without opening it; tapping it opens it to change. Plan my day isn't on the card or in the list (it has its
/// own Save day).
final class SavedDaysBuild: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods"])
        let new = a.buttons["New day"].firstMatch
        check(new.waitForExistence(timeout: 15), "the Saved days card has New day")
        // (the Plan my day tile further down is its own way in, so look for the card's old button by its id)
        check(!a.buttons["Plan a day"].exists && !el(a, "saved-days-plan").exists, "the card has only New day, no Plan my day")
        guard new.exists else { return }
        new.tap()
        let addB = el(a, "day-add-breakfast")
        check(addB.waitForExistence(timeout: 8), "New day opens with each meal and Add a food")
        let save = a.navigationBars.buttons["Save"].firstMatch
        check(save.exists && !save.isEnabled, "Save waits for a name and a food")
        guard addB.exists else { return }
        addB.tap()
        let pick = el(a, "pick-food")
        if pick.waitForExistence(timeout: 10) { chooseFood(a, pick) }
        check(el(a, "day-food").waitForExistence(timeout: 6), "the picked food is in the day")
        let name = a.textFields.matching(NSPredicate(format: "identifier != %@", "foods-search")).firstMatch // the day's name, not Foods' search
        if name.waitForExistence(timeout: 3) { name.tap(); name.typeText("Rest day") }
        shot(a, "new-day")
        check(save.isEnabled, "Save is on with a name and a food")
        save.tap()
        let card = a.staticTexts["Saved days"].firstMatch
        check(card.waitForExistence(timeout: 6), "saving goes back to Foods")
        card.tap()
        let row = a.staticTexts["Rest day"].firstMatch
        check(row.waitForExistence(timeout: 6), "Rest day is listed in Saved days")
        check(!el(a, "saved-days-planner").exists, "Saved days has no Plan my day row")
        shot(a, "saved-days")
        // the newest day is first; Log asks which day (tomorrow is empty in the demo, so nothing is skipped)
        let log = el(a, "saved-day-log")
        check(log.exists, "each saved day has a Log button")
        if log.exists {
            log.tap()
            let add = a.navigationBars.buttons["Add"].firstMatch
            check(add.waitForExistence(timeout: 6), "Log asks which day")
            a.buttons["Tomorrow"].firstMatch.tap()
            if add.isEnabled { add.tap() }
            check(el(a, "added-note").waitForExistence(timeout: 6), "it says the day was added")
        }
        row.tap()
        check(a.navigationBars["Edit day"].waitForExistence(timeout: 6) && el(a, "day-food").waitForExistence(timeout: 6),
              "tapping it opens it with its food")
        a.terminate()
    } }
}

/// The round + on Foods' lists logs without leaving them: one of your foods (its amount screen, then Add) and a saved
/// meal (which meal and day, then Add), each saying it's in.
final class LogFromLists: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods", "-open", "mine"])
        let plus = el(a, "log-row")
        check(plus.waitForExistence(timeout: 15), "My foods has a + on each food")
        guard plus.exists else { return }
        plus.tap()
        let add = a.navigationBars.buttons["Add"].firstMatch
        check(add.waitForExistence(timeout: 8), "+ opens the food's amount, ready to add")
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: add)], timeout: 8)
        add.tap()
        check(el(a, "added-note").waitForExistence(timeout: 6), "adding it says it's in today")
        a.navigationBars.buttons.element(boundBy: 0).tap()
        let meals = a.staticTexts["Meals"].firstMatch
        if meals.waitForExistence(timeout: 6) { meals.tap() }
        let mealPlus = el(a, "log-row")
        check(mealPlus.waitForExistence(timeout: 8), "Meals has a + on each meal")
        guard mealPlus.exists else { return }
        mealPlus.tap()
        let addMeal = a.navigationBars.buttons["Add"].firstMatch
        check(addMeal.waitForExistence(timeout: 6) && a.buttons["Tomorrow"].firstMatch.exists, "+ asks which meal and day")
        a.buttons["Tomorrow"].firstMatch.tap()
        addMeal.tap()
        check(el(a, "added-note").waitForExistence(timeout: 6), "the meal goes in and it says so")
        shot(a, "log-from-meals")
        a.terminate()
    } }
}

/// A recipe in a saved day opens like in the Diary, with its ingredients to change (it used to do nothing).
final class SavedDayRecipe: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods", "-open", "newday"])
        let addB = el(a, "day-add-breakfast")
        check(addB.waitForExistence(timeout: 15), "New day opens")
        guard addB.exists else { return }
        addB.tap()
        let search = el(a, "add-search")
        check(search.waitForExistence(timeout: 8), "the food picker opens")
        check(!a.navigationBars.buttons["Cancel"].exists, "the picker opens on the day's own screen (back button), not as a sheet on top")
        search.tap(); search.typeText("Oven potatoes")
        let hit = a.buttons.matching(identifier: "pick-food").matching(NSPredicate(format: "label CONTAINS[c] 'Oven potatoes'")).firstMatch
        check(hit.waitForExistence(timeout: 10), "the recipe is found")
        guard hit.exists else { return }
        chooseFood(a, hit)
        let row = el(a, "day-food")
        check(row.waitForExistence(timeout: 6), "the recipe is in the day")
        row.tap()
        check(a.staticTexts.matching(NSPredicate(format: "label ==[c] 'Ingredients'")).firstMatch.waitForExistence(timeout: 8),
              "tapping it shows its ingredients, ready to change")
        check(!a.navigationBars.buttons["Cancel"].exists, "it opens on the same screen with a back button, not as another sheet on top")
        shot(a, "saved-day-recipe")
        let save = a.navigationBars.buttons["Save"].firstMatch
        if save.exists { save.tap() }
        check(row.waitForExistence(timeout: 6), "Save goes back to the day with the recipe still in it")
        a.terminate()
    } }
}

/// Adding to a saved day is the Diary's Add food, saved meals included, and a meal shows as a meal.
final class SavedDayMeal: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods", "-open", "newday"])
        let addB = el(a, "day-add-breakfast")
        check(addB.waitForExistence(timeout: 15), "New day opens")
        guard addB.exists else { return }
        addB.tap()
        check(el(a, "add-search").waitForExistence(timeout: 8) && a.buttons["My foods"].exists, "Add a food is the Diary's Add food, with its tabs")
        a.buttons["My foods"].firstMatch.tap()
        let meal = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Usual breakfast'")).firstMatch
        check(meal.waitForExistence(timeout: 8), "your saved meals are there to add")
        guard meal.exists else { shot(a, "saved-day-meal-missing"); return }
        meal.tap()
        check(a.staticTexts["1 food added"].waitForExistence(timeout: 5), "the tray says it was added")
        goBack(a)
        let row = el(a, "day-food")
        check(row.waitForExistence(timeout: 6), "the meal is in the day")
        check((row.value as? String) == "Meal", "it shows as a meal, with the meal icon", "value \(row.value ?? "none")")
        shot(a, "saved-day-meal")
        a.terminate()
    } }
}

/// A recipe's ingredients: press, hold and drag the potatoes above the oil.
final class RecipeReorder: UITest {
    @MainActor func test() { checks {
        let r = launch(["-tab", "foods", "-open", "recipe"])
        let oil = r.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'Sunflower'")).firstMatch
        let potato = r.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'Potato'")).firstMatch
        check(oil.waitForExistence(timeout: 15) && potato.exists, "the demo recipe shows its oil and potatoes")
        guard oil.exists, potato.exists else { shot(r, "recipe-missing"); return }
        if potato.frame.minY > r.frame.height - 200 { r.swipeUp(velocity: .slow); sleep(1) }
        shot(r, "recipe-0-start")
        let p = spot(text: "Potato"), o = spot(text: "Sunflower")
        @MainActor func ys() -> (Int, Int) { let l = look(r); return (l.text("Potato").map { Int($0.midY) } ?? -1, l.text("Sunflower").map { Int($0.midY) } ?? -1) }
        drag(p, to: o, dy: 0.0)
        let first = ys()
        if first.0 > first.1 { note("the drag didn't take: once more"); sleep(1); drag(p, to: o, dy: 0.0) }
        shot(r, "recipe-1-reorder")
        let (py, oy) = ys()
        check(py >= 0 && py < oy, "dragging the potatoes above the oil", "potato \(py) oil \(oy)")
        r.terminate()
    } }
}

/// Possible duplicates (the demo has a protein shake saved twice): Merge leaves no copies, Undo brings it back.
final class Duplicates: UITest {
    @MainActor func test() { checks {
        let dp = launch(["-tab", "foods", "-open", "mine"])
        let row = el(dp, "dup-row")
        check(row.waitForExistence(timeout: 15), "My foods shows Possible duplicates for the demo's copy")
        guard row.exists else { shot(dp, "duplicates-missing"); return }
        row.tap()
        let merge = el(dp, "dup-merge")
        _ = merge.waitForExistence(timeout: 5)
        shot(dp, "duplicates")
        merge.tap()
        check(dp.staticTexts["No copies left"].firstMatch.waitForExistence(timeout: 5), "merging leaves no copies")
        let undo = dp.buttons["Undo"].firstMatch
        check(undo.exists, "Undo is offered")
        if undo.exists { undo.tap() }
        check(merge.waitForExistence(timeout: 5), "Undo brings the copy back")
        dp.terminate()
    } }
}

/// The tab bar stays on screen in My foods and right after going back (it used to vanish for a second).
final class TabBarInMyFoods: UITest {
    @MainActor func test() { checks {
        let tb = launch(["-tab", "foods"])
        let mine = tb.buttons.containing(NSPredicate(format: "label BEGINSWITH 'My foods'")).firstMatch
        check(mine.waitForExistence(timeout: 15), "Foods has the My foods card")
        guard mine.exists else { shot(tb, "tabbar-missing"); return }
        mine.tap(); settle(1.5)
        check(tab(tb, "Diary").isHittable, "the tab bar shows in My foods")
        tb.navigationBars.buttons.element(boundBy: 0).tap(); settle(0.3)
        check(tab(tb, "Diary").isHittable, "the tab bar shows right after going back")
        tb.terminate()
    } }
}

/// Plan › Someone else: the demo's saved person shows their numbers; Clear starts again.
final class GuestPlan: UITest {
    @MainActor func test() { checks {
        let gp = launch(["-tab", "you", "-open", "guest"])
        let card = el(gp, "guest-result")
        check(card.waitForExistence(timeout: 15), "the saved person's numbers show")
        guard card.exists else { shot(gp, "guest-missing"); return }
        let numbers = label(card) ?? ""
        check(numbers.contains("Maintenance") && numbers.contains("Protein"), "the numbers include maintenance and protein", numbers)
        shot(gp, "guest-0-filled")
        gp.buttons["Clear"].firstMatch.tap()
        check(gp.staticTexts["Add sex, age, weight and height"].firstMatch.waitForExistence(timeout: 5) && running, "Clear empties it")
        gp.terminate()
    } }
}

/// Number fields in forms: tapping the label opens the keypad.
final class FormKeypad: UITest {
    @MainActor func test() { checks {
        let n = launch(["-tab", "foods", "-open", "newfood"])
        let cal = n.staticTexts["Calories"].firstMatch
        check(cal.waitForExistence(timeout: 15), "the new food form shows Calories")
        guard cal.exists else { shot(n, "form-missing"); return }
        cal.tap()
        check(n.keyboards.firstMatch.waitForExistence(timeout: 8), "tapping the Calories label brings up the keypad")
        shot(n, "form-keyboard")
        n.terminate()
    } }
}

/// Search in Foods: one search on the Foods page finds your foods, recipes, meals and saved days (a meal by a food in
/// it too), and each list has its own search.
final class FoodsSearch: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods"])
        let field = el(a, "foods-search")
        check(field.waitForExistence(timeout: 15), "Foods has a search box")
        guard field.exists else { return }
        field.tap(); field.typeText("lentil")
        let hits = a.buttons.matching(identifier: "foods-hit")
        check(hits.matching(NSPredicate(format: "label CONTAINS[c] 'lentil soup'")).firstMatch.waitForExistence(timeout: 6),
              "searching \"lentil\" finds Mum's lentil soup in My foods")
        check(!hits.matching(NSPredicate(format: "label CONTAINS[c] 'Oven potatoes'")).firstMatch.exists, "and nothing that doesn't match")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "banana")
        check(hits.matching(NSPredicate(format: "label CONTAINS[c] 'Usual breakfast'")).firstMatch.waitForExistence(timeout: 6),
              "searching \"banana\" finds the meal with a banana in it")
        shot(a, "foods-search")
        el(a, "foods-search-clear").tap()
        let mine = a.staticTexts["My foods"].firstMatch
        check(mine.waitForExistence(timeout: 6), "clearing the search brings the cards back")
        mine.tap()
        let title = a.navigationBars.staticTexts["My foods"].firstMatch
        let listField = el(a, "foods-search")
        check(title.waitForExistence(timeout: 6) && listField.waitForExistence(timeout: 6), "My foods has the same search box")
        guard listField.exists, title.exists else { return }
        let before = title.frame
        listField.tap(); listField.typeText("shake")
        // the page stays put: the title doesn't slide away while you search, or come back with a jump after
        check(title.exists && abs(title.frame.minY - before.minY) < 2, "searching leaves the title where it was",
              "title \(before.minY) then \(title.exists ? title.frame.minY : -1)")
        check(a.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Protein shake'")).firstMatch.waitForExistence(timeout: 6),
              "searching My foods for \"shake\" keeps the protein shake")
        check(!a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'lentil'")).firstMatch.exists, "and hides the lentil soup")
        shot(a, "foods-list-search")
        // back on Foods its own search box is there at once
        a.navigationBars.buttons.firstMatch.tap()
        check(el(a, "foods-search").exists, "coming back to Foods, its search box is there straight away")
        a.terminate()
    } }
}

/// Changing one of your foods asks whether to update where it's used, says how many, and updating does it: saving it
/// again with nothing different asks nothing, because everything already has the new numbers.
final class UpdateWhereUsed: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods", "-open", "mine"])
        let plus = el(a, "log-row") // the first food: Protein shake, 160 kcal a scoop
        check(plus.waitForExistence(timeout: 15), "My foods opens")
        guard plus.exists else { return }
        plus.tap()
        let add = a.navigationBars.buttons["Add"].firstMatch
        if add.waitForExistence(timeout: 8) {
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: add)], timeout: 8)
            add.tap()
        }
        check(el(a, "added-note").waitForExistence(timeout: 6), "the shake is in today's diary")
        let row = a.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Protein shake'")).firstMatch
        row.tap()
        let kcal = a.textFields.matching(NSPredicate(format: "value == '160'")).firstMatch
        check(kcal.waitForExistence(timeout: 6), "its editor opens with 160 kcal")
        guard kcal.exists else { return }
        kcal.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        kcal.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "200")
        a.navigationBars.buttons["Save"].firstMatch.tap()
        check(el(a, "uses-title").waitForExistence(timeout: 8), "saving asks whether to update where it's used")
        let ahead = el(a, "uses-ahead")
        check(ahead.exists && (label(ahead) ?? "").contains("1"), "it says it's in today's diary once", label(ahead) ?? "no row")
        shot(a, "update-where-used")
        el(a, "uses-update").tap()
        check(a.navigationBars["Edit food"].waitForNonExistence(timeout: 6), "updating closes the question and the editor")
        // saved again as it is: nothing left with the old numbers, so nothing to ask
        row.tap()
        let save = a.navigationBars.buttons["Save"].firstMatch
        if save.waitForExistence(timeout: 6) { save.tap() }
        let closed = a.navigationBars["Edit food"].waitForNonExistence(timeout: 8)
        check(closed && !el(a, "uses-title").exists, "saving it again asks nothing: today's shake already has the new numbers")
        a.terminate()
    } }
}

/// Changing a meal you've logged: it asks whether to update the logged copy, and updating does it.
final class MealUpdateWhereUsed: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods"])
        let meals = a.staticTexts["Meals"].firstMatch
        check(meals.waitForExistence(timeout: 15), "Foods opens")
        meals.tap()
        let plus = el(a, "log-row")
        check(plus.waitForExistence(timeout: 8), "Meals opens")
        guard plus.exists else { return }
        plus.tap()
        let add = a.navigationBars.buttons["Add"].firstMatch
        if add.waitForExistence(timeout: 6) { add.tap() }
        check(el(a, "added-note").waitForExistence(timeout: 6), "Usual breakfast is in today's diary")
        let meal = a.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Usual breakfast'")).firstMatch
        meal.tap()
        let banana = a.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Banana'")).firstMatch
        check(banana.waitForExistence(timeout: 6), "the meal opens with its banana")
        guard banana.exists else { return }
        banana.swipeLeft()
        let remove = a.buttons["Remove"].firstMatch
        if remove.waitForExistence(timeout: 4) { remove.tap() }
        a.navigationBars.buttons["Save"].firstMatch.tap()
        check(el(a, "uses-title").waitForExistence(timeout: 8), "saving the meal asks whether to update the logged one")
        check(el(a, "uses-ahead").exists, "it lists today's diary")
        el(a, "uses-update").tap()
        check(a.navigationBars["Edit meal"].waitForNonExistence(timeout: 6), "updating closes the question and the meal")
        meal.tap()
        let save = a.navigationBars.buttons["Save"].firstMatch
        if save.waitForExistence(timeout: 6) { save.tap() }
        let closed = a.navigationBars["Edit meal"].waitForNonExistence(timeout: 8)
        check(closed && !el(a, "uses-title").exists, "saving it again asks nothing: the logged meal is already the new one")
        a.terminate()
    } }
}
