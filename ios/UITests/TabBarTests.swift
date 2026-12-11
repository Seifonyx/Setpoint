import XCTest
import UIKit

// The tab bar and the screens it opens, on demo data. One test per class (UITest.swift says why).

/// The bar shrinks while you scroll down, comes back full size when you switch tabs, keeps every tab's name, and the
/// green + is drawn in the middle on every tab and never goes missing mid-switch (it used to blink off, showing the
/// system's small plain +, while the glass highlight slid between tabs).
final class TabBarShrinkAndPlus: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "diary"])
        check(app.buttons["Previous day"].firstMatch.waitForExistence(timeout: 15), "the Diary opens")
        settle(1)
        let diary = app.tabBars.buttons["Diary"].firstMatch
        let full = height(diary)
        check(full > 0, "the Diary tab shows in the bar", "\(full) pt tall")
        check(greenPlus(app), "the green + shows in the middle of the bar on the Diary")
        check(whitePlus(app), "the + on it is white, like the app's other green buttons")

        app.swipeUp(velocity: .slow); settle(1)
        let compact = height(diary)
        check(compact > 0 && compact < full * 0.95, "scrolling down shrinks the bar", "\(full) → \(compact) pt")
        check(greenPlus(app), "the green + shrinks with the bar and still shows")
        shot(app, "tabbar-compact")

        // switching tabs brings the bar back full size, with every name, and the + stays
        for name in ["Foods", "You", "Diary"] {
            app.tabBars.buttons[name].firstMatch.tap(); settle(1)
            let h = height(diary)
            check(abs(h - full) < 2, "on \(name) the bar is full size again", "\(h) pt (full \(full))")
            let names = ["Diary", "Progress", "Foods", "You"].filter { app.tabBars.buttons[$0].firstMatch.exists }
            check(names.count == 4, "on \(name) every tab keeps its name", names.joined(separator: ", "))
            check(greenPlus(app), "on \(name) the green + shows in the middle of the bar")
        }
        shot(app, "tabbar-full")
        // the app counts, frame by frame, when the system hid its own + mid-switch (that used to take the green
        // button with it) and any frame the green button was missing while the bar was on screen
        // (and tapping the open tab again, where it last flickered)
        for name in ["Progress", "Foods", "Foods", "Progress", "You", "Diary", "Diary"] { app.tabBars.buttons[name].firstMatch.tap() }
        // and switching to Foods with Saved days open in it (the + jumped to the top of the screen there)
        app.tabBars.buttons["Foods"].firstMatch.tap()
        let card = app.staticTexts["Saved days"].firstMatch
        if card.waitForExistence(timeout: 5) { card.tap() }
        check(app.navigationBars["Saved days"].waitForExistence(timeout: 5), "Saved days is open in Foods")
        for name in ["Diary", "Foods", "Progress", "Foods", "Diary", "Foods"] { app.tabBars.buttons[name].firstMatch.tap() }
        let counts = (try? plusTab(app).snapshot())?.value as? String ?? ""
        let parts = counts.split(separator: " ").compactMap { Int($0) }
        check(parts.count == 6 && parts[1] == 0 && parts[2] == 0, "the green + never went missing or under the bar while switching tabs",
              "system + hidden \(parts.first ?? -1) frames, green missing \(parts.count > 1 ? parts[1] : -1), covered \(parts.count > 2 ? parts[2] : -1), bar faded \(parts.count > 3 ? parts[3] : -1)")
        check(parts.count == 6 && parts[4] == 0, "the green + never left the bottom of the screen",
              "frames up the screen \(parts.count > 4 ? parts[4] : -1), wrong places ignored \(parts.last ?? -1)")
        app.terminate()
    } }

    @MainActor private func height(_ e: XCUIElement) -> CGFloat { (try? e.snapshot())?.frame.height ?? 0 }
    @MainActor private func plusTab(_ app: XCUIApplication) -> XCUIElement {
        app.tabBars.buttons.matching(NSPredicate(format: "label == 'Add' OR label == 'Add food'")).firstMatch
    }

    /// Looks at the screen itself around the + tab: most points of a small square there must be Setpoint's green (the
    /// + runs along the middle lines, so only the points off them are looked at).
    @MainActor private func greenPlus(_ app: XCUIApplication) -> Bool {
        let plus = app.tabBars.buttons.matching(NSPredicate(format: "label == 'Add' OR label == 'Add food'")).firstMatch
        guard plus.waitForExistence(timeout: 5), let f = (try? plus.snapshot())?.frame else { return false }
        guard abs(f.midX - app.frame.midX) < 40 else { return false } // the + is the middle tab
        let img = XCUIScreen.main.screenshot().image
        var green = 0, seen = 0
        for dx in stride(from: -12.0, through: 12.0, by: 6.0) {
            for dy in stride(from: -12.0, through: 12.0, by: 6.0) where abs(dx) > 3 && abs(dy) > 3 { // off the +'s strokes
                guard let p = pixel(img, CGPoint(x: f.midX + dx, y: f.midY + dy)) else { continue }
                seen += 1
                if p.g > p.r + 40 && p.g > p.b + 12 { green += 1 }
            }
        }
        if green * 2 < seen { note("around the +: \(green) of \(seen) points green") }
        return seen > 0 && green * 2 >= seen
    }

    /// The + itself: its middle and its arms are white (it used to be black).
    @MainActor private func whitePlus(_ app: XCUIApplication) -> Bool {
        let plus = app.tabBars.buttons.matching(NSPredicate(format: "label == 'Add' OR label == 'Add food'")).firstMatch
        guard let f = (try? plus.snapshot())?.frame else { return false }
        let img = XCUIScreen.main.screenshot().image
        let spots = [(0.0, 0.0), (0, -5), (0, 5), (-5, 0), (5, 0)]
        let white = spots.compactMap { pixel(img, CGPoint(x: f.midX + $0.0, y: f.midY + $0.1)) }.filter { $0.r > 200 && $0.g > 200 && $0.b > 200 }.count
        if white < 3 { note("on the +: \(white) of \(spots.count) points white") }
        return white >= 3
    }

    /// One pixel of a screenshot, at a point in screen points.
    private func pixel(_ img: UIImage, _ p: CGPoint) -> (r: Int, g: Int, b: Int)? {
        guard let cg = img.cgImage else { return nil }
        let x = Int(p.x * img.scale), y = Int(p.y * img.scale)
        guard x >= 0, y >= 0, x < cg.width, y < cg.height else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
            return true
        }
        return drawn ? (Int(px[0]), Int(px[1]), Int(px[2])) : nil
    }
}

/// Progress waits in the background (it used to redo its sums after every change on the Diary, holding the Diary up)
/// and catches up when you open it: a weigh-in changed on the Diary moves the trend as soon as Progress opens.
final class ProgressCatchesUp: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "progress"])
        let trend = el(app, "trend-weight")
        check(trend.waitForExistence(timeout: 15), "Progress opens with your trend weight")
        settle(1.5) // the number counts up as the page opens
        let before = label(trend) ?? ""
        app.tabBars.buttons["Diary"].firstMatch.tap()
        let tile = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Weight'")).firstMatch
        check(tile.waitForExistence(timeout: 10), "the Diary has the weight tile")
        guard tile.exists else { return }
        tile.tap()
        let box = app.textFields["Weight"].firstMatch
        check(box.waitForExistence(timeout: 6), "the weight sheet opens")
        guard box.exists else { return }
        box.tap()
        if let v = box.value as? String, !v.isEmpty, v != "Weight" { box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count)) }
        box.typeText("40")
        app.navigationBars.buttons["Save"].firstMatch.tap()
        app.tabBars.buttons["Progress"].firstMatch.tap()
        // a weigh-in far below the trend pulls it down
        let moved = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: trend)], timeout: 8) == .completed
        check(!before.isEmpty && moved, "Progress shows the new trend as soon as it opens", "\(before) → \(label(trend) ?? "")")
        app.terminate()
    } }
}

/// You › Plan opens straight away with your daily target (the same number the You page shows), and its pages open and
/// come back, twice over (the numbers are only redrawn when they change).
final class PlanOpens: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "you"])
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plan'")).firstMatch
        check(row.waitForExistence(timeout: 15), "You has the Plan row")
        guard row.exists else { return }
        settle(1)
        let youKcal = (label(row) ?? "").components(separatedBy: CharacterSet(charactersIn: "0123456789,").inverted).filter { $0.count >= 3 }.first ?? ""
        for round in 1...2 {
            let start = Date()
            row.tap()
            let target = app.staticTexts["Daily target"].firstMatch
            let opened = target.waitForExistence(timeout: 10)
            let secs = Date().timeIntervalSince(start)
            // (about 3 s of that is XCUITest itself on a quick build-server Mac, 4 on a slow one; the old pause was far longer)
            check(opened && secs < 8, "round \(round): Plan opens with its daily target", String(format: "%.1f s", secs))
            if round == 1 {
                let same = !youKcal.isEmpty && app.staticTexts[youKcal].firstMatch.exists
                check(same, "Plan's target is the number on the You page", youKcal)
                shot(app, "plan-open")
            }
            let goal = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Goal'")).firstMatch
            check(goal.waitForExistence(timeout: 5), "round \(round): Plan has the Goal row")
            if goal.exists {
                goal.tap()
                check(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Goal weight'")).firstMatch.waitForExistence(timeout: 5),
                      "round \(round): the Goal page opens with Goal weight")
                app.navigationBars.buttons.element(boundBy: 0).tap(); settle(1)
            }
            check(target.waitForExistence(timeout: 5), "round \(round): back on Plan")
            app.navigationBars.buttons.element(boundBy: 0).tap(); settle(1)
            check(row.waitForExistence(timeout: 5) && row.isHittable, "round \(round): back on You")
        }
        app.terminate()
    } }
}

/// Settings › Tab bar check: the app counts the tab bar's glitches on the phone itself. After scrolling the Diary down
/// and a little back up (where the bar used to shrink and grow over and over) and switching tabs, it shows all zeros.
final class TabBarCheckScreen: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "diary"])
        check(app.buttons["Previous day"].firstMatch.waitForExistence(timeout: 15), "the Diary opens")
        app.swipeUp(velocity: .slow)                    // down the page: the bar shrinks once
        app.swipeDown(velocity: .slow)                  // a little back up, then down again: it doesn't flip back and forth
        app.swipeUp(velocity: .slow)
        app.tabBars.buttons["Foods"].firstMatch.tap()   // a tab tapped right after it shrank: full again, not a bounce
        // back on the Diary at its top, a short scroll near the top (where the bar's change used to move the page back
        // to the top and grow the bar straight back)
        app.tabBars.buttons["Diary"].firstMatch.tap()
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
        for name in ["Progress", "You"] { app.tabBars.buttons[name].firstMatch.tap() }
        let settings = app.buttons["Settings"].firstMatch
        check(settings.waitForExistence(timeout: 8), "You has Settings")
        guard settings.exists else { return }
        settings.tap()
        let row = el(app, "tabbar-check")
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .fast) }
        check(row.exists, "Settings has Tab bar check")
        guard row.exists else { shot(app, "tabbar-check-missing"); return }
        row.tap()
        check(el(app, "check-result").waitForExistence(timeout: 5), "it opens")
        let s = look(app)
        func n(_ id: String) -> Int { Int(s.items.first { $0.id == id }?.value ?? "") ?? -1 }
        check(n("check-missing") == 0, "the + was never missing", "\(n("check-missing")) frames")
        check(n("check-place") == 0, "the + never left the bar", "\(n("check-place")) frames")
        check(n("check-covered") == 0, "nothing covered the +", "\(n("check-covered")) frames")
        check(n("check-bounces") == 0, "the bar never shrank and grew straight back", "\(n("check-bounces")) times")
        check(n("check-resizes") > 0, "it really counts (the bar's size changes were seen)", "\(n("check-resizes")) changes")
        shot(app, "tabbar-check")
        app.terminate()
    } }
}
