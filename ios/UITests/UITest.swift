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
        app.launchArguments = ["-demo", "YES"] + args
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
    /// Where a row is (its middle), or -1 when it isn't on screen. Read from a snapshot, which can't fail the test
    /// when the list unloads the row between asking and reading (e.frame would).
    @MainActor func y(_ e: XCUIElement) -> Int { (try? e.snapshot()).map { Int($0.frame.midY) } ?? -1 }
    @MainActor var running: Bool { XCUIApplication().state == .runningForeground }

    /// Press and hold `what`, then drag it to a point inside `to` (dy: 0 = its top edge, 1 = its bottom edge).
    /// True when the list reported a move (its -movelog line changed).
    @MainActor @discardableResult
    func drag(_ what: XCUIElement, to: XCUIElement, dy: CGFloat) -> Bool {
        // both ends in the open middle of the screen (not under the top bar or the tab bar): how far a swipe scrolls
        // varies from run to run, so nudge the list a little until they are
        let app = XCUIApplication()
        // (a quick flick coasts on and overshot: once it left banana under the top bar, so the press hit the bar)
        for _ in 0..<5 {
            let top = min(y(what), y(to)), bottom = max(y(what), y(to))
            let step: CGFloat
            if top < 170 { step = 0.1 } else if bottom > 740 && top > 260 { step = -0.1 } else { break }
            // slow, and held at the end, so the list stops where it's put instead of coasting
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5 + step)),
                       withVelocity: .slow, thenHoldForDuration: 0.4)
            sleep(2)
        }
        // the nudging can scroll a row out of the list (it unloads it): say so instead of failing on a missing row
        guard y(what) >= 0, y(to) >= 0 else { note("row scrolled off screen before the drag: skipped"); return false }
        let mv = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'mv'")).firstMatch
        let before = mv.exists ? mv.label : ""
        // a press that lands while the list is still settling after a scroll doesn't pick the row up (on a real iPhone
        // too): if the list reported no move, press again once
        for attempt in 0..<2 {
            if attempt > 0 { note("drag didn't start, pressing again"); sleep(2) }
            let a = what.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let b = to.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy))
            a.press(forDuration: 0.8, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.8)
            sleep(1)
            if (mv.exists ? mv.label : "") != before || !mv.exists { break }
        }
        note("list said: \(mv.exists ? mv.label : "(no log)")")
        return !mv.exists || mv.label != before
    }

    /// The Diary on demo data, scrolled so Breakfast's foods sit in the open middle. Nil if the rows never showed.
    @MainActor func diaryForDragging(_ extra: [String] = []) -> XCUIApplication? {
        let app = launch(["-tab", "diary", "-movelog"] + extra)
        guard el(app, "food-a0").waitForExistence(timeout: 15) else { check(false, "the Diary's demo foods show"); return nil }
        app.swipeUp(velocity: .slow)
        sleep(3) // let the list stop coasting before pressing
        return app
    }
}
