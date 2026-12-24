import XCTest

/// What every UI test shares. Each test is a class of its own with one `test()`, independent of the others (it launches
/// the app on demo data itself), so one failing or hanging doesn't take the rest with it. A test proves things with check(...):
/// one line per check, and at the end "<Name> checks: X of Y right -- PASS" (or FAIL), written to
/// $SHOTS/results/<Name>.txt and printed, so one line tells the result. Screenshots go to $SHOTS.
class UITest: XCTestCase {
    private var out: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory()) }
    private var lines: [String] = []
    private var right = 0, total = 0
    var testName: String { String(describing: type(of: self)) }

    /// Runs a test's checks and ends with its one result line. A test that proves nothing fails.
    @MainActor func checks(_ body: () -> Void) {
        lines = []; right = 0; total = 0
        body()
        result()
    }
    /// The same, for a test that waits for things.
    @MainActor func checks(_ body: @MainActor () async -> Void) async {
        lines = []; right = 0; total = 0
        await body()
        result()
    }
    @MainActor private func result() {
        let pass = total > 0 && right == total
        let last = "\(testName) checks: \(right) of \(total) right -- \(pass ? "PASS" : "FAIL")"
        lines.append(last); write(); print(last)
        if total == 0 { XCTFail("\(testName) made no checks") }
    }
    /// One thing the test proves, with what was seen (shown either way, so a failure says why).
    func check(_ ok: Bool, _ what: String, _ seen: String = "") {
        total += 1; if ok { right += 1 }
        let l = "\(ok ? "ok  " : "FAIL") \(what)\(seen.isEmpty ? "" : " · \(seen)")"
        lines.append(l); write(); print("[\(testName)] \(l)")
        if !ok { XCTFail("\(what) \(seen)") }
    }
    /// Something worth knowing that isn't a check.
    func note(_ s: String) { lines.append("     " + s); write(); print("[\(testName)]      \(s)") }
    private func write() {
        let dir = out.appendingPathComponent("results")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? lines.joined(separator: "\n").appending("\n").write(to: dir.appendingPathComponent("\(testName).txt"), atomically: true, encoding: .utf8)
    }

    /// The app on demo data (dates moved to end today; nothing is saved or synced).
    @MainActor func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "YES", "-uitest", "YES"] + args // -uitest: no opening animation
        app.launch()
        return app
    }
    @MainActor func shot(_ app: XCUIApplication, _ name: String) {
        try? app.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(name).png"))
    }
    /// An element's text, read in one step (it can disappear between asking whether it exists and reading it).
    @MainActor func label(_ e: XCUIElement) -> String? { (try? e.snapshot())?.label }
    /// A short pause for the screen to settle.
    func settle(_ seconds: Double = 0.4) { Thread.sleep(forTimeInterval: seconds) }
    /// Waits until an element's text changes (or appears), instead of a fixed pause.
    @MainActor func waitForChange(_ e: XCUIElement, from old: String, timeout: Double) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if e.exists && e.label != old { return }; Thread.sleep(forTimeInterval: 0.25) }
    }
    @MainActor func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    /// A tab in Setpoint's tab bar by its English name ("Diary", "Progress", "Foods", "You"), or "Add" for the green +.
    @MainActor func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement { app.buttons["tab-\(name.lowercased())"].firstMatch }
    /// In Add food opened to choose foods (inside a saved day, meal or recipe): opens the food, adds it at its usual
    /// amount, and goes back to the screen it was opened from.
    @MainActor func chooseFood(_ app: XCUIApplication, _ row: XCUIElement) {
        row.tap()
        let add = app.navigationBars.buttons["Add"].firstMatch
        if add.waitForExistence(timeout: 8) { add.tap() }
        _ = el(app, "add-search").waitForExistence(timeout: 5)
        goBack(app)
    }
    /// The back button of a screen pushed inside a sheet.
    @MainActor func goBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        (back.exists ? back : app.navigationBars.buttons.element(boundBy: 0)).tap()
    }
    /// Where a row is (its middle), or -1 when it isn't on screen. Read from a snapshot, which can't fail the test
    /// when the list unloads the row between asking and reading (e.frame would).
    @MainActor func y(_ e: XCUIElement) -> Int { (try? e.snapshot()).map { Int($0.frame.midY) } ?? -1 }
    @MainActor var running: Bool { XCUIApplication().state == .runningForeground }

    /// One look at the whole screen: every element's test name, text, kind and place, read in one go. Each separate
    /// query (el, y, exists) reads the whole screen again, 1 to 4 s on the Diary, so a test that needs several rows'
    /// places reads them all from one look.
    struct Look {
        struct Item { let id: String; let label: String; let type: XCUIElement.ElementType; let frame: CGRect; var value = "" }
        let items: [Item]
        func frame(_ id: String) -> CGRect? { items.first { $0.id == id }?.frame }
        /// Where a row is (its middle), or -1 when it isn't on screen.
        func y(_ id: String) -> Int { frame(id).map { Int($0.midY) } ?? -1 }
        /// The first text that contains these words.
        func text(_ words: String) -> CGRect? { items.first { $0.type == .staticText && $0.label.localizedCaseInsensitiveContains(words) }?.frame }
        /// The Diary's drag log (-movelog): the last move the list reported, nil when it isn't shown.
        var moveLog: String? { items.first { $0.type == .staticText && $0.label.hasPrefix("mv ") }?.label }
    }
    @MainActor func look(_ app: XCUIApplication) -> Look {
        guard let s = try? app.snapshot() else { return Look(items: []) }
        var out: [Look.Item] = []
        func walk(_ e: any XCUIElementSnapshot) {
            out.append(.init(id: e.identifier, label: e.label, type: e.elementType, frame: e.frame, value: (e.value as? String) ?? ""))
            for c in e.children { walk(c) }
        }
        walk(s)
        return Look(items: out)
    }
    /// A place on screen, found in a look: a row by its test name (`spot("food-a0")`) or a text by its words.
    typealias Spot = (Look) -> CGRect?
    func spot(_ id: String) -> Spot { { $0.frame(id) } }
    func spot(text words: String) -> Spot { { $0.text(words) } }
    /// A point on screen, from a look (pressing by element made XCUITest find each row again, several times per drag).
    @MainActor func point(_ app: XCUIApplication, _ r: CGRect, dy: CGFloat = 0.5) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: r.midX, dy: r.minY + r.height * dy))
    }

    /// Press and hold `what`, then drag it to a point inside `to` (dy: 0 = its top edge, 1 = its bottom edge).
    /// True when the list reported a move (its -movelog line changed).
    @MainActor @discardableResult
    func drag(_ what: Spot, to: Spot, dy: CGFloat) -> Bool {
        // both ends in the open middle of the screen (not under the top bar or the tab bar): how far a swipe scrolls
        // varies from run to run, so nudge the list a little until they are
        let app = XCUIApplication()
        var l = look(app)
        // (a quick flick coasts on and overshot: once it left banana under the top bar, so the press hit the bar)
        for _ in 0..<5 {
            guard let a = what(l), let b = to(l) else { break }
            let top = min(a.midY, b.midY), bottom = max(a.midY, b.midY)
            let step: CGFloat
            if top < 170 { step = 0.1 } else if bottom > 740 && top > 260 { step = -0.1 } else { break }
            // slow, and held at the end, so the list stops where it's put instead of coasting
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5 + step)),
                       withVelocity: .slow, thenHoldForDuration: 0.4)
            sleep(1)
            l = look(app)
        }
        // the nudging can scroll a row out of the list (it unloads it): say so instead of failing on a missing row
        guard what(l) != nil, to(l) != nil else { note("row scrolled off screen before the drag: skipped"); return false }
        let before = l.moveLog
        // a press that lands while the list is still settling after a scroll doesn't pick the row up (on a real iPhone
        // too): if the list reported no move, press again once
        for attempt in 0..<2 {
            if attempt > 0 { note("drag didn't start, pressing again"); sleep(1); l = look(app) }
            guard let a = what(l), let b = to(l) else { break }
            point(app, a).press(forDuration: 0.8, thenDragTo: point(app, b, dy: dy), withVelocity: .slow, thenHoldForDuration: 0.8)
            sleep(1)
            l = look(app)
            if l.moveLog != before || l.moveLog == nil { break }
        }
        note("list said: \(l.moveLog ?? "(no log)")")
        return l.moveLog == nil || l.moveLog != before
    }

    /// The Diary on demo data, scrolled so Breakfast's foods sit in the open middle. Nil if the rows never showed.
    @MainActor func diaryForDragging(_ extra: [String] = []) -> XCUIApplication? {
        let app = launch(["-tab", "diary", "-movelog"] + extra)
        guard el(app, "food-a0").waitForExistence(timeout: 15) else { check(false, "the Diary's demo foods show"); return nil }
        app.swipeUp(velocity: .slow) // (XCUITest waits for the list to stop before going on)
        sleep(1)
        return app
    }
}
