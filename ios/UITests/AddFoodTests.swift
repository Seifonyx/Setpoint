import XCTest

// Add food and the front door (sign-in), on demo data. One test per class (UITest.swift says why).

/// A food's amount: tapping the middle of the amount's line (not the number box) brings up the keypad.
final class AmountKeypad: UITest {
    @MainActor func test() { checks {
        let f = launch(["-tab", "diary", "-sheet", "food"])
        let row = el(f, "amount-row")
        check(row.waitForExistence(timeout: 15), "the food shows its amount line")
        guard row.exists else { shot(f, "amount-missing"); return }
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
        check(f.keyboards.firstMatch.waitForExistence(timeout: 8), "tapping the middle of the line brings up the keypad")
        shot(f, "amount-keyboard")
        f.terminate()
    } }
}

/// The camera button lists its three ways in.
final class CameraMenu: UITest {
    @MainActor func test() { checks {
        let cm = launch(["-tab", "diary", "-sheet", "add"])
        let cam = cm.buttons["Camera"].firstMatch
        check(cam.waitForExistence(timeout: 15), "Add food has the camera button")
        guard cam.exists else { shot(cm, "camera-missing"); return }
        cam.tap(); _ = cm.buttons["Snap your plate"].firstMatch.waitForExistence(timeout: 8)
        let ways = ["Snap your plate", "Scan barcode", "Scan a nutrition label"].filter { cm.buttons[$0].firstMatch.exists }
        check(ways.count == 3, "the camera menu offers its three ways in", ways.joined(separator: ", "))
        check(!cm.buttons["Plate from your photos"].firstMatch.exists, "your photos are inside each camera, not in the menu")
        shot(cm, "camera-menu")
        cm.terminate()
    } }
}

/// The same camera menu in Add food opened the usual way, with the green + in the tab bar.
final class CameraMenuFromPlus: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "diary"])
        let plus = tab(app, "Add")
        check(plus.waitForExistence(timeout: 15), "the tab bar has its green +")
        guard plus.exists else { return }
        plus.tap()
        let cam = app.buttons["Camera"].firstMatch
        check(cam.waitForExistence(timeout: 8), "the + opens Add food with its camera button")
        guard cam.exists else { shot(app, "plus-camera-missing"); return }
        cam.tap(); _ = app.buttons["Scan barcode"].firstMatch.waitForExistence(timeout: 8)
        let ways = ["Snap your plate", "Scan barcode", "Scan a nutrition label"].filter { app.buttons[$0].firstMatch.exists }
        check(ways.count == 3, "its camera menu offers its three ways in", ways.joined(separator: ", "))
        shot(app, "plus-camera-menu")
        app.terminate()
    } }
}

/// Selecting several in My foods takes a recipe and a saved meal too, and Plan puts them on the day as planned.
final class SelectSeveral: UITest {
    @MainActor func test() { checks {
        let sp = launch(["-tab", "diary", "-sheet", "add", "-addtab", "mine"])
        let several = sp.buttons["Select several"].firstMatch
        check(several.waitForExistence(timeout: 15), "My foods has Select several")
        guard several.exists else { shot(sp, "select-missing"); return }
        several.tap(); _ = sp.staticTexts["Oven potatoes"].firstMatch.waitForExistence(timeout: 8)
        for name in ["Oven potatoes", "Usual breakfast"] { sp.staticTexts[name].firstMatch.tap() }
        settle()
        let tray = sp.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'selected'")).firstMatch
        check(tray.exists && tray.label.hasPrefix("2"), "a recipe and a saved meal can both be selected", tray.exists ? tray.label : "(no tray)")
        shot(sp, "select-meal-recipe")
        sp.buttons["Plan"].firstMatch.tap(); settle(1)
        (sp.buttons["Done"].firstMatch.exists ? sp.buttons["Done"] : sp.buttons["Cancel"]).firstMatch.tap(); settle(1.5) // back to the Diary
        // the dial's "+N planned": the demo starts with a planned protein bar (+210)
        // the dial reads "+210 planned", and VoiceOver hears "210 kcal planned, not eaten yet" (what the test sees)
        let texts = sp.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'planned'")).allElementsBoundByIndex.compactMap { label($0) }
        let planned = texts.compactMap { s -> Int? in s.range(of: #"[0-9,]+ (kcal )?planned"#, options: .regularExpression).map { Int(s[$0].filter(\.isNumber)) ?? 0 } }.max() ?? 0
        check(planned > 210, "Plan adds them to today as planned", "+\(planned) planned (the demo starts at +210)")
        shot(sp, "select-planned-diary")
        sp.terminate()
    } }
}

/// The sort and filter menu: Verified only is a normal choice.
final class FilterMenu: UITest {
    @MainActor func test() { checks {
        let fm = launch(["-tab", "diary", "-sheet", "add"])
        let pill = fm.buttons["Sort"].firstMatch
        check(pill.waitForExistence(timeout: 15), "Add food has the sort and filter button")
        guard pill.exists else { shot(fm, "filter-missing"); return }
        pill.tap()
        let v = fm.buttons["Verified only"].firstMatch
        check(v.waitForExistence(timeout: 8) && v.isEnabled, "Verified only is there and can be chosen")
        shot(fm, "filter-menu")
        fm.terminate()
    } }
}

/// ⋯ then New: a food, a recipe or a meal.
final class NewMenu: UITest {
    @MainActor func test() { checks {
        let nw = launch(["-tab", "diary", "-sheet", "add"])
        let more = nw.buttons["More ways to add"].firstMatch
        check(more.waitForExistence(timeout: 15), "Add food has More ways to add")
        guard more.exists else { shot(nw, "new-missing"); return }
        more.tap()
        let new = nw.buttons["New"].firstMatch
        check(new.waitForExistence(timeout: 8), "⋯ offers New")
        guard new.exists else { shot(nw, "new-missing"); return }
        new.tap(); _ = nw.buttons["Recipe"].firstMatch.waitForExistence(timeout: 8)
        let kinds = ["Food", "Recipe", "Meal"].filter { nw.buttons[$0].firstMatch.exists }
        check(kinds.count == 3, "New offers a food, a recipe and a meal", kinds.joined(separator: ", "))
        shot(nw, "new-menu")
        nw.terminate()
    } }
}

/// The microphone: allow the permission prompts and see that the app keeps going.
final class VoiceInput: UITest {
    @MainActor func test() { checks {
        let m = launch(["-tab", "diary", "-sheet", "add"])
        let mic = el(m, "add-voice")
        check(mic.waitForExistence(timeout: 15), "Add food has the microphone")
        guard mic.exists else { shot(m, "voice-missing"); return }
        mic.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            settle(1)
            for b in ["Allow", "OK", "Allow While Using App"] where springboard.buttons[b].exists { springboard.buttons[b].tap(); break }
        }
        settle(2)
        check(running, "the app keeps running after the microphone opens")
        shot(m, "voice-1")
        m.terminate()
    } }
}

/// The front door: the form's own checks, a sign-in the server refuses, and the switch to Create account.
final class SignInForm: UITest {
    @MainActor func test() { checks {
        let a = launch(["-auth", "signin"])
        let submit = el(a, "auth-submit")
        check(submit.waitForExistence(timeout: 15), "the sign-in card shows")
        guard submit.exists else { shot(a, "auth-missing"); return }
        settle()
        let err = el(a, "auth-error")
        submit.tap()
        check(err.waitForExistence(timeout: 8) && err.label == "Enter your email", "an empty form asks for the email", err.exists ? err.label : "(nothing)")
        let mail = a.textFields["auth-email"].firstMatch
        mail.tap(); mail.typeText("not-an-email")
        submit.tap(); settle()
        check(err.exists && err.label == "That email doesn't look right.", "a bad email is caught", err.exists ? err.label : "(nothing)")
        mail.tap(); mail.typeText("@example.com")
        let pw = a.secureTextFields["auth-password"].firstMatch
        pw.tap(); pw.typeText("wrong-password-1")
        shot(a, "auth-filled")
        submit.tap()
        waitForChange(err, from: err.exists ? err.label : "", timeout: 15) // the server answers (a refusal)
        check(err.exists && err.label == "Wrong email or password." && submit.exists, "a refused sign-in says so and stays on the form",
              err.exists ? err.label : "(nothing)")
        shot(a, "auth-refused")
        let switcher = el(a, "auth-switch")
        if switcher.exists { switcher.tap(); settle() }
        check(submit.exists && submit.label == "Create account" && el(a, "auth-google").exists, "the switch turns it into Create account, with Google",
              submit.exists ? submit.label : "(gone)")
        shot(a, "auth-switch")
        a.terminate()
    } }
}
