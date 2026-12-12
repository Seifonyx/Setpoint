import XCTest
import UIKit

// The tab bar and the screens it opens, on demo data. One test per class (UITest.swift says why).

/// Setpoint's own glass tab bar: the system's bar is gone, the five places sit left to right with the green + in the
/// middle, the + is green with a white + and stays exactly where it is on every tab, on a screen pushed inside a tab
/// and in every screenshot taken straight after a tap (no frame where it's missing). The bar shrinks while you scroll
/// down and is full again on a tab switch, sliding a finger along it opens the tab you let go on, and tapping the open
/// tab again scrolls its page back to the top.
final class TabBarShrinkAndPlus: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "diary"])
        check(app.buttons["Previous day"].firstMatch.waitForExistence(timeout: 15), "the Diary opens")
        check(tab(app, "Add").waitForExistence(timeout: 5), "Setpoint's tab bar is there")
        check(app.tabBars.count == 0, "the system's tab bar isn't drawn at all", "\(app.tabBars.count) system bars")

        let l = look(app)
        let names = ["diary", "progress", "add", "foods", "you"]
        let xs = names.map { l.frame("tab-\($0)")?.midX ?? -1 }
        check(!xs.contains(-1) && zip(xs, xs.dropFirst()).allSatisfy { $0 < $1 }, "Diary, Progress, +, Foods and You, left to right",
              xs.map { String(Int($0)) }.joined(separator: " "))
        guard let home = l.frame("tab-add"), let diaryFull = l.frame("tab-diary") else { shot(app, "tabbar-missing"); return }
        check(abs(home.midX - app.frame.midX) < 2, "the + is in the middle of the screen", "\(Int(home.midX)) of \(Int(app.frame.width))")
        check(home.midY > app.frame.height * 0.85, "the bar sits at the bottom of the screen", "+ at \(Int(home.midY)) of \(Int(app.frame.height))")
        check(tab(app, "Diary").isSelected, "the Diary is the open tab")
        check(greenPlus(app, home), "the + is a green circle")
        check(whitePlus(app, home), "the + on it is white, like the app's other green buttons")
        shot(app, "tabbar-full")

        // scrolling down shrinks it; the + shrinks with it and stays green
        app.swipeUp(velocity: .slow); settle(1)
        let c = look(app)
        let small = c.frame("tab-add") ?? .zero, diarySmall = c.frame("tab-diary") ?? .zero
        check(diarySmall.height > 0 && diarySmall.height < diaryFull.height * 0.9, "scrolling down shrinks the bar",
              "\(Int(diaryFull.height)) → \(Int(diarySmall.height)) pt")
        check(small.height > 0 && small.height < home.height && abs(small.midX - home.midX) < 2, "the + shrinks with it, still in the middle",
              "\(Int(home.height)) → \(Int(small.height)) pt")
        check(greenPlus(app, small), "the small + is still green")
        shot(app, "tabbar-compact")

        // every tab: full size again, the right tab open, the + green and exactly where it was (not Progress: its
        // drawing animations keep the app busy, and every question asked there waits for them)
        for name in ["Foods", "You", "Diary"] {
            tab(app, name).tap(); settle(0.8)
            let f = look(app).frame("tab-add") ?? .zero
            check(f.integral == home.integral, "on \(name) the + is full size, in the same place", "\(f.integral) (was \(home.integral))")
            check(tab(app, name).isSelected, "\(name) is the open tab")
            check(greenPlus(app, home), "on \(name) the + is green")
        }

        // straight after each tap, before anything settles: the + is there in every screenshot
        var seen = 0
        let quick = ["Foods", "Diary", "You", "Foods", "You", "Diary"]
        for name in quick {
            tab(app, name).tap()
            if greenPlus(app, home) { seen += 1 }
        }
        check(seen == quick.count, "the + never goes missing as you switch tabs", "green in \(seen) of \(quick.count) shots taken right after a tap")

        // a screen pushed inside a tab keeps the bar, and the + doesn't move
        tab(app, "Foods").tap()
        let card = app.staticTexts["Saved days"].firstMatch
        if card.waitForExistence(timeout: 5) { card.tap() }
        check(app.navigationBars["Saved days"].waitForExistence(timeout: 5), "Saved days is open in Foods")
        let pushed = look(app).frame("tab-add") ?? .zero
        check(pushed.integral == home.integral && greenPlus(app, home) && app.tabBars.count == 0, "in Saved days the green + stays put",
              "\(pushed.integral)")
        tab(app, "Foods").tap()
        check(app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'My foods'")).firstMatch.waitForExistence(timeout: 5),
              "tapping Foods again goes back to its main screen")

        // slide a finger along the bar from Diary to You: You opens
        let b = look(app)
        if let from = b.frame("tab-diary"), let to = b.frame("tab-you") {
            point(app, from).press(forDuration: 0.15, thenDragTo: point(app, to))
            settle(0.8)
        }
        check(tab(app, "You").isSelected, "sliding along the bar opens the tab you let go on")

        // tapping the open tab on its main screen scrolls it back to the top
        let plan = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plan'")).firstMatch
        check(plan.waitForExistence(timeout: 8), "You has the Plan row at its top")
        let top = y(plan)
        app.swipeUp(velocity: .fast); app.swipeUp(velocity: .fast); settle(1)
        let down = y(plan) // -1 once the list has let the row go
        tab(app, "You").tap(); settle(1.2)
        let back = plan.waitForExistence(timeout: 5) ? y(plan) : -1
        // (back within a large title's height of where it was: the title may stay small)
        check(down < top - 40 && back > 0 && abs(back - top) < 70 && plan.isHittable, "tapping You again scrolls back to the top",
              "Plan row at \(top), scrolled to \(down), back at \(back)")

        // letting go off the mark still opens the nearest tab: well above the bar, and on the + after sliding past it
        // (the bar is looked at again before each slide: it may be small after the scrolling above, full after a switch)
        let at = { (x: CGFloat, y: CGFloat) in app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        @MainActor func slide(from: String, to: (_ target: CGRect, _ add: CGRect) -> CGPoint, target: String) {
            let l = look(app)
            guard let f = l.frame("tab-\(from)"), let t = l.frame("tab-\(target)"), let add = l.frame("tab-add") else {
                note("the bar's tabs aren't on screen"); return
            }
            let p = to(t, add)
            at(f.midX, f.midY).press(forDuration: 0.15, thenDragTo: at(p.x, p.y))
            settle(0.8)
        }
        slide(from: "you", to: { t, _ in CGPoint(x: t.midX + 6, y: t.minY - 70) }, target: "progress")
        check(tab(app, "Progress").isSelected, "letting go above the bar opens the tab under your finger")
        slide(from: "progress", to: { _, a in CGPoint(x: a.midX + a.width * 0.3, y: a.midY) }, target: "foods")
        check(tab(app, "Foods").isSelected, "letting go on the + after sliding right opens Foods")
        slide(from: "you", to: { _, a in CGPoint(x: a.midX - a.width * 0.3, y: a.midY) }, target: "progress")
        check(tab(app, "Progress").isSelected, "letting go on the + after sliding left opens Progress")
        app.terminate()
    } }

    /// Looks at the screen itself around the +: most points of a small square there must be Setpoint's green (the
    /// + runs along the middle lines, so only the points off them are looked at).
    @MainActor private func greenPlus(_ app: XCUIApplication, _ f: CGRect) -> Bool {
        let img = XCUIScreen.main.screenshot().image
        let r = min(12, f.width * 0.3)
        var green = 0, seen = 0
        for dx in stride(from: -r, through: r, by: r / 2) {
            for dy in stride(from: -r, through: r, by: r / 2) where abs(dx) > 3 && abs(dy) > 3 { // off the +'s strokes
                guard let p = pixel(img, CGPoint(x: f.midX + dx, y: f.midY + dy)) else { continue }
                seen += 1
                if p.g > p.r + 40 && p.g > p.b + 12 { green += 1 }
            }
        }
        if green * 2 < seen { note("around the +: \(green) of \(seen) points green") }
        return seen > 0 && green * 2 >= seen
    }

    /// The + itself: its middle and its arms are white.
    @MainActor private func whitePlus(_ app: XCUIApplication, _ f: CGRect) -> Bool {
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
        tab(app, "Diary").tap()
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
        tab(app, "Progress").tap()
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
