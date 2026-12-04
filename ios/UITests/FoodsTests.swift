import XCTest

// The Foods tab and Plan › Someone else, on demo data. One test per class (UITest.swift says why).

/// Foods shows the Saved days card and the two tiles (Repeating, Plan my day), and Plan my day opens from its tile.
final class FoodsCards: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "foods"])
        check(app.staticTexts["Saved days"].firstMatch.waitForExistence(timeout: 15), "Foods shows the Saved days card")
        app.swipeUp(velocity: .slow); settle(1)
        let tiles = el(app, "tile-repeating").exists && el(app, "tile-planner").exists
        check(tiles, "Foods shows the Repeating and Plan my day tiles")
        shot(app, "foods-cards")
        guard tiles else { return }
        el(app, "tile-planner").tap()
        check(app.buttons["Add to diary"].firstMatch.waitForExistence(timeout: 15) && running, "Plan my day opens with Add to diary")
        settle(1)
        shot(app, "planner-open")
        app.terminate()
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
        drag(potato, to: oil, dy: 0.0)
        if y(potato) > y(oil) { note("the drag didn't take: once more"); sleep(2); drag(potato, to: oil, dy: 0.0) }
        shot(r, "recipe-1-reorder")
        check(y(potato) >= 0 && y(potato) < y(oil), "dragging the potatoes above the oil", "potato \(y(potato)) oil \(y(oil))")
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
        check(tb.tabBars.buttons["Diary"].firstMatch.isHittable, "the tab bar shows in My foods")
        tb.navigationBars.buttons.element(boundBy: 0).tap(); settle(0.3)
        check(tb.tabBars.buttons["Diary"].firstMatch.isHittable, "the tab bar shows right after going back")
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
        check(n.keyboards.firstMatch.waitForExistence(timeout: 3), "tapping the Calories label brings up the keypad")
        shot(n, "form-keyboard")
        n.terminate()
    } }
}
