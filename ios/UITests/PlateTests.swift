import XCTest

/// Snap your plate in the app, on a drawn plate and an answer written out here (no camera, key or internet). Which
/// foods an answer becomes is checked on its own, by engine/plate-check.js.
extension UITest {
    var platePhoto: String { Bundle(for: UITest.self).path(forResource: "plate", ofType: "jpg") ?? "" }
    /// An answer as Gemini sends it, in a file the app can open.
    func plateAnswer(_ items: String) -> String {
        let text = "{\"items\":[\(items)]}".replacingOccurrences(of: "\"", with: "\\\"")
        let f = NSTemporaryDirectory() + "plate-\(testName).json"
        try? "{\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"\(text)\"}]}}]}".write(toFile: f, atomically: true, encoding: .utf8)
        return f
    }
    func plateFood(_ name: String, _ also: String, _ grams: Int, _ n: [Double], x: Int, y: Int, more: String = "") -> String {
        "{\"name\":\"\(name)\",\"arabic\":\"\",\"also\":[\"\(also)\"],\"brand\":\"\",\"grams\":\(grams),\"count\":0,\"kcal100\":\(n[0]),\"protein100\":\(n[1]),\"carbs100\":\(n[2]),\"fat100\":\(n[3]),\"x\":\(x),\"y\":\(y)\(more)}"
    }
}

/// The foods, their amounts, and adding them to the diary.
final class PlateInApp: UITest {
    @MainActor func test() { checks {
        let answer = plateAnswer([
            plateFood("White rice, cooked", "rice", 180, [130, 2.7, 28, 0.3], x: 375, y: 390, more: ",\"sure\":\"yes\",\"weighed\":false"),
            plateFood("Koshari", "koshari", 252, [150, 5, 27, 3], x: 600, y: 400, more: ",\"sure\":\"yes\",\"weighed\":true"),
            plateFood("Zorblax", "zorblax", 90, [150, 8, 12, 8], x: 500, y: 690, more: ",\"sure\":\"no\",\"weighed\":false")
        ].joined(separator: ","))
        let app = launch(["-tab", "diary", "-sheet", "add", "-platephoto", platePhoto, "-plateanswer", answer])
        let add = app.buttons["plate-add"].firstMatch
        let ok = add.waitForExistence(timeout: 40)
        check(running && ok, "the plate is looked at")
        settle(1) // (the foods fade in)
        shot(app, "plate")
        guard ok else { return }
        var l = look(app)
        check(l.text("White rice") != nil && l.text("Koshari") != nil, "its foods are listed")
        check(l.text("Weight read from the scale") != nil, "a kitchen scale's weight says so")
        check(l.text("Not in the food list") != nil, "a food the list doesn't have is left to choose")
        // (180 g of rice is 234, 252 g of koshari 381: only the two known foods count)
        check(add.label.contains("2 foods"), "only known foods are added", add.label)
        let amounts = { (l: Look) in l.items.filter { $0.type == .button && $0.label.hasSuffix(" g") }.map(\.label) }
        check(amounts(l).contains("180 g") && amounts(l).contains("252 g"), "with their amounts", amounts(l).joined(separator: ", "))
        let was = add.label
        app.buttons["plate-plus-1"].firstMatch.tap()
        waitForChange(add, from: was, timeout: 5)
        l = look(app)
        check(amounts(l).contains("200 g") && add.label != was, "more goes up to the next round amount", amounts(l).joined(separator: ", ") + " · " + add.label)
        // the amount's own screen opens with this amount, and changes it
        app.buttons["200 g"].firstMatch.tap()
        let box = app.textFields["Amount"].firstMatch
        check(box.waitForExistence(timeout: 10) && (box.value as? String) == "200", "tapping the amount opens it", (box.value as? String) ?? "no box")
        box.tap(); box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "150")
        app.navigationBars.buttons["Done"].firstMatch.tap()
        check(app.buttons["150 g"].firstMatch.waitForExistence(timeout: 10), "a typed amount comes back to the plate")
        let total = add.label
        add.tap()
        _ = el(app, "add-search").waitForExistence(timeout: 10)
        check(!add.exists, "adding closes the plate")
        check(look(app).text("2 foods added") != nil, "both foods are in the diary", total)
        shot(app, "plate-added")
        app.terminate()
    } }
}

/// When it can't: said plainly, with something to do about it. And nothing is sent before it's turned on.
final class PlateCant: UITest {
    @MainActor func test() { checks {
        var app = launch(["-tab", "diary", "-sheet", "add", "-platephoto", platePhoto, "-plateanswer", "limit"])
        check(app.staticTexts["That's all for today"].firstMatch.waitForExistence(timeout: 40), "the daily limit is explained")
        let other = app.buttons["Search for the food"].firstMatch.waitForExistence(timeout: 5)
        check(other, "with another way to add it", other ? "" : look(app).items.filter { $0.type == .button }.map(\.label).joined(separator: ", "))
        shot(app, "plate-limit")
        app.terminate()
        app = launch(["-tab", "diary", "-sheet", "add", "-platephoto", platePhoto, "-plateanswer", plateAnswer("")])
        check(app.staticTexts["No food in this photo"].firstMatch.waitForExistence(timeout: 40), "a photo with no food says so")
        app.terminate()
        app = launch(["-tab", "diary", "-sheet", "add"])
        let cam = app.buttons["Camera"].firstMatch
        guard cam.waitForExistence(timeout: 30) else { check(false, "Add food opened"); return }
        cam.tap()
        let snap = app.buttons["Snap your plate"].firstMatch
        guard snap.waitForExistence(timeout: 8) else { check(false, "the camera menu opens"); shot(app, "plate-setup"); return }
        snap.tap()
        check(app.navigationBars["Plate photos"].firstMatch.waitForExistence(timeout: 10), "the first time, it says where photos go before the camera opens")
        let on = app.navigationBars.buttons["Turn on"].firstMatch
        check(on.exists && !on.isEnabled, "and stays off without a key")
        shot(app, "plate-setup")
        app.terminate()
    } }
}
