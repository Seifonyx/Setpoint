import XCTest

// Swiping a page down never throws your changes away (App/KeepChanges.swift), on demo data. One test per class
// (UITest.swift says why).

extension UITest {
    /// Swipes the open sheet down by its title bar, as if to close it.
    @MainActor func swipeSheetDown(_ app: XCUIApplication) {
        let bar = label(app.navigationBars.buttons["Cancel"].firstMatch) == nil ? 120 : app.navigationBars.buttons["Cancel"].firstMatch.frame.midY
        let top = app.coordinate(withNormalizedOffset: .zero), w = app.frame.width, h = app.frame.height
        top.withOffset(CGVector(dx: w / 2, dy: bar))
            .press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: w / 2, dy: h * 0.92)), withVelocity: .fast, thenHoldForDuration: 0)
    }
    /// Takes the banana out of the open meal (105 kcal less).
    @MainActor func removeBanana(_ app: XCUIApplication, _ banana: XCUIElement) {
        guard banana.waitForExistence(timeout: 6) else { return }
        banana.swipeLeft()
        let remove = app.buttons["Remove"].firstMatch
        if remove.waitForExistence(timeout: 4) { remove.tap() }
        _ = banana.waitForNonExistence(timeout: 4)
    }
}

/// A logged meal: untouched, a swipe down closes it as before. Changed, it stays open and asks; Keep editing keeps it
/// open with the change, and Save puts the change in the Diary.
final class SwipeDownSaves: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "diary"])
        guard openYogurtBowl(a) else { return }
        swipeSheetDown(a)
        check(el(a, "detail-kcal").waitForNonExistence(timeout: 5) && !a.alerts.firstMatch.exists, "nothing changed: swiping down just closes it")
        el(a, "food-m1").tap()
        check(el(a, "detail-kcal").waitForExistence(timeout: 8), "it opens again")
        removeBanana(a, el(a, "meal-part-Banana"))
        let k = mealKcal(a)
        check(k > 0 && k < 200, "taking the banana out lowers the meal's calories", "\(k) kcal")
        swipeSheetDown(a)
        let ask = a.alerts["Save your changes?"].firstMatch
        check(ask.waitForExistence(timeout: 5), "swiping it down now asks whether to save")
        shot(a, "swipe-down-asks")
        guard ask.exists else { return }
        ask.buttons["Keep editing"].tap()
        check(ask.waitForNonExistence(timeout: 4) && mealKcal(a) == k, "Keep editing stays on the meal with the change", "\(mealKcal(a)) kcal")
        swipeSheetDown(a)
        if ask.waitForExistence(timeout: 5) { ask.buttons["Save"].tap() }
        check(el(a, "detail-kcal").waitForNonExistence(timeout: 6), "Save closes the meal")
        let shown = a.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", String(k))).firstMatch.waitForExistence(timeout: 5)
        check(shown, "and the Diary has the change", label(el(a, "food-m1")) ?? "")
        a.terminate()
    } }
}

/// The same question's Discard changes closes the meal and leaves the Diary as it was.
final class SwipeDownDiscards: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "diary"])
        guard openYogurtBowl(a) else { return }
        let k0 = mealKcal(a)
        removeBanana(a, el(a, "meal-part-Banana"))
        swipeSheetDown(a)
        let ask = a.alerts["Save your changes?"].firstMatch
        check(ask.waitForExistence(timeout: 5), "swiping a changed meal down asks first")
        guard ask.exists else { return }
        ask.buttons["Discard changes"].tap()
        check(el(a, "detail-kcal").waitForNonExistence(timeout: 6), "Discard changes closes it")
        el(a, "food-m1").tap()
        _ = el(a, "detail-kcal").waitForExistence(timeout: 8)
        let part = el(a, "meal-part-Banana").waitForExistence(timeout: 6)
        check(part && mealKcal(a) == k0, "the meal is as it was", "\(k0) → \(mealKcal(a)) kcal")
        a.terminate()
    } }
}

/// A saved recipe: an ingredient added with Add food is still there when you come back, and swiping down asks before
/// losing it. (Coming back used to load the saved recipe again, without it.)
final class RecipeKeepsIngredient: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods", "-open", "recipe"])
        let add = a.buttons["Add ingredient"].firstMatch
        check(add.waitForExistence(timeout: 15), "the recipe opens")
        guard add.exists else { return }
        if !add.isHittable { a.swipeUp(velocity: .slow) }
        add.tap()
        let search = el(a, "add-search")
        if search.waitForExistence(timeout: 8) { search.tap(); search.typeText("banana") }
        let pick = el(a, "pick-food")
        check(pick.waitForExistence(timeout: 10), "Add ingredient finds a banana")
        guard pick.exists else { return }
        chooseFood(a, pick)
        let banana = a.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] 'Banana'")).firstMatch
        _ = add.waitForExistence(timeout: 6)
        settle(1) // long enough for the saved recipe to have been loaded over it
        check(banana.exists, "back on the recipe, the banana is in it")
        shot(a, "recipe-ingredient-kept")
        swipeSheetDown(a)
        let ask = a.alerts["Save your changes?"].firstMatch
        check(ask.waitForExistence(timeout: 5), "swiping the recipe down asks whether to save")
        guard ask.exists else { return }
        ask.buttons["Save"].tap()
        let keep = el(a, "uses-keep") // it may ask where else to update
        if keep.waitForExistence(timeout: 3) { keep.tap() }
        check(add.waitForNonExistence(timeout: 8), "Save closes the recipe")
        a.staticTexts["Oven potatoes"].firstMatch.tap()
        check(add.waitForExistence(timeout: 8) && banana.waitForExistence(timeout: 5), "opened again, the banana was saved")
        a.terminate()
    } }
}

/// A meal inside a saved day: a change is in the day as soon as you go back, no Save needed there; and swiping the new
/// day down asks before losing it (it has no name yet, so it can't be saved, only kept or discarded).
final class SavedDayKeepsChange: UITest {
    @MainActor func test() { checks {
        let a = launch(["-tab", "foods", "-open", "newday"])
        let addB = el(a, "day-add-breakfast")
        check(addB.waitForExistence(timeout: 15), "New day opens")
        guard addB.exists else { return }
        addB.tap()
        let mine = a.buttons["My foods"].firstMatch
        if mine.waitForExistence(timeout: 8) { mine.tap() }
        let meal = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Usual breakfast'")).firstMatch
        check(meal.waitForExistence(timeout: 8), "your saved meals are there to add")
        guard meal.exists else { return }
        meal.tap()
        _ = a.staticTexts["1 food added"].waitForExistence(timeout: 5)
        goBack(a)
        let row = el(a, "day-food"), totals = el(a, "day-totals")
        check(row.waitForExistence(timeout: 6), "the meal is in the day")
        guard row.exists else { return }
        let before = label(totals) ?? ""
        row.tap()
        removeBanana(a, el(a, "meal-part-Banana"))
        settle(1)
        goBack(a)
        _ = totals.waitForExistence(timeout: 6)
        waitForChange(totals, from: before, timeout: 5)
        let after = label(totals) ?? ""
        check(!before.isEmpty && !after.isEmpty && after != before, "going back keeps the change in the day", "\(before) → \(after)")
        swipeSheetDown(a)
        let ask = a.alerts["Discard your changes?"].firstMatch
        check(ask.waitForExistence(timeout: 5), "swiping the new day down asks before losing it")
        guard ask.exists else { return }
        ask.buttons["Discard changes"].tap()
        check(totals.waitForNonExistence(timeout: 6), "Discard changes closes it")
        a.terminate()
    } }
}
