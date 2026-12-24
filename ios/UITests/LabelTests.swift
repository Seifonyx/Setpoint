import JavaScriptCore
import UIKit
import XCTest

// Nutrition labels: photos of them (UITests/Labels, made by tools/labels/make.py) through the app's own reader.

/// The engine, away from the main thread as in the app.
actor LabelJudge {
    private let js = JSContext()!
    init(_ code: String) { js.evaluateScript(code) }
    func judge(_ passes: [[LabelLine]]) -> LabelRead? {
        guard let d = try? JSONEncoder().encode(passes),
              let t = js.objectForKeyedSubscript("SP").invokeMethod("readLabel", withArguments: [String(decoding: d, as: UTF8.self)])?.toString() else { return nil }
        return try? JSONDecoder().decode(LabelRead.self, from: Data(t.utf8))
    }
}
/// What a photo's label says: calories, protein, carbs, fat, the weight they're for, and the rest.
struct LabelWant { let photo: String; let use: String; let core: [Double]; let g: Double; let n: [String: Double] }

extension UITest {
    func labelPhoto(_ name: String) -> String? { Bundle(for: UITest.self).path(forResource: "label-\(name)", ofType: "jpg") }

    @MainActor func readLabels(_ wants: [LabelWant]) async {
        guard let f = Bundle(for: UITest.self).path(forResource: "engine", ofType: "js"), let code = try? String(contentsOfFile: f, encoding: .utf8) else { check(false, "the engine is in the tests"); return }
        let judge = LabelJudge(code)
        for w in wants {
            guard let p = labelPhoto(w.photo), let image = UIImage(contentsOfFile: p) else { check(false, "the photo \(w.photo) is in the tests"); continue }
            let t = Date()
            let (r, cut) = await LabelOCR.read(image) { await judge.judge($0) }
            let took = String(format: "%.1f s", Date().timeIntervalSince(t))
            let c = r?.main, got: [Double] = [c?.kcal, c?.p, c?.c, c?.f, c?.g].map { $0 ?? -1 }
            let bad = zip(got, w.core + [w.g]).contains { abs($0 - $1) > 0.051 }
            let wrong = w.n.filter { abs((c?.n[$0.key] ?? -1) - $0.value) > 0.051 }.map { "\($0.key) \(c?.n[$0.key] ?? -1), not \($0.value)" }
            check(!bad && r?.use == w.use, "\(w.photo): calories, protein, carbs, fat and weight", "\(got) for \(r?.use ?? "nothing") in \(took)")
            check(wrong.isEmpty, "\(w.photo): the rest of the label", wrong.joined(separator: "; "))
            if cut.size.width < 100 { check(false, "\(w.photo): the photo is cut to the label") }
            if bad || !wrong.isEmpty, let up = LabelOCR.upright(image) {
                for s in [LabelOCR.Step.plain, .arabic] {
                    note("read \(s): " + LabelOCR.lines(up, s, area: nil).map { "\($0.t) @\(Int($0.x1)),\(Int($0.y1))" }.joined(separator: " | "))
                }
            }
        }
    }
}

/// The numbers come out right from photos of labels: straight, tilted, in shadow, dim, with two columns, on a dark pack
/// with a glare. No app is opened: the reader and the engine are built into the tests.
final class LabelPhotos: UITest {
    static let us: [String: Double] = ["sat": 1, "trans": 0, "na": 160, "fib": 4, "sug": 12, "ca": 260, "fe": 8]
    static let eu: [String: Double] = ["sat": 4.3, "sug": 14.4, "na": 32]
    @MainActor func test() async { await checks {
        await self.readLabels([
            .init(photo: "us-straight", use: "serving", core: [230, 3, 37, 8], g: 55, n: Self.us),
            .init(photo: "us-angle", use: "serving", core: [230, 3, 37, 8], g: 55, n: Self.us),
            .init(photo: "bar-dim", use: "serving", core: [210, 20, 22, 7], g: 60, n: ["sat": 2.5, "na": 190, "fib": 5, "sug": 3]),
            .init(photo: "eu-table", use: "serving", core: [158, 2, 17.1, 8.9], g: 30, n: Self.eu),
            .init(photo: "eu-dark-pack", use: "serving", core: [158, 2, 17.1, 8.9], g: 30, n: Self.eu),
        ])
    } }
}

/// The harder ones: far away in the picture, on a red can, English and Arabic together, Arabic only, lying on its side,
/// and a photo with no label at all, which gives nothing rather than something made up.
final class LabelPhotosHard: UITest {
    @MainActor func test() async { await checks {
        await self.readLabels([
            .init(photo: "per100-far", use: "hundred", core: [250, 8, 32, 10], g: 100, n: ["sat": 3.5, "sug": 1.2, "na": 440]),
            .init(photo: "drink-red", use: "hundred", core: [42, 0, 10.6, 0], g: 100, n: ["sug": 10.6]),
            .init(photo: "english-arabic", use: "serving", core: [130, 2, 15, 7], g: 25, n: ["sat": 3, "na": 170, "sug": 1]),
            .init(photo: "arabic", use: "hundred", core: [450, 7.5, 60, 20], g: 100, n: ["sat": 9, "sug": 12, "fib": 3, "na": 320]),
            .init(photo: "eu-sideways", use: "serving", core: [158, 2, 17.1, 8.9], g: 30, n: LabelPhotos.eu),
        ])
        if let p = self.labelPhoto("none"), let image = UIImage(contentsOfFile: p) {
            let judge = LabelJudge((try? String(contentsOfFile: Bundle(for: UITest.self).path(forResource: "engine", ofType: "js") ?? "", encoding: .utf8)) ?? "")
            let (r, _) = await LabelOCR.read(image) { await judge.judge($0) }
            self.check((r?.found ?? 0) == 0, "a photo with no label gives nothing", "\(r?.found ?? 0) numbers")
        } else { self.check(false, "the photo with no label is in the tests") }
    } }
}

/// In the app: a photographed label (the crash was here) fills in a new food beside its photo, Save goes on to its
/// amount to log it, and a photo with no label says so and offers another try.
final class LabelInApp: UITest {
    @MainActor func test() { checks {
        guard let photo = labelPhoto("eu-table"), let none = labelPhoto("none") else { check(false, "the photos are in the tests"); return }
        let app = launch(["-tab", "diary", "-sheet", "add", "-labelphoto", photo])
        let ok = el(app, "label-sure").waitForExistence(timeout: 40)
        check(running && ok, "the label is read and its numbers add up")
        shot(app, "label-read")
        guard ok else { return }
        // the numbers are further down the form: what every box says on the way there, then back to the top
        let boxes = { () -> [String] in
            var seen: [String] = []
            for _ in 0..<2 { app.swipeUp(velocity: .slow); seen += self.look(app).items.filter { $0.type == .textField }.map(\.value) }
            for _ in 0..<2 { app.swipeDown(velocity: .fast) }
            return seen
        }
        var b = boxes()
        check(["158", "2", "17.1", "8.9", "30"].allSatisfy { b.contains($0) }, "a serving's numbers are filled in", b.joined(separator: ", "))
        app.buttons["100 g"].firstMatch.tap(); settle()
        b = boxes()
        check(["525", "6.6", "57", "29.5", "100"].allSatisfy { b.contains($0) }, "100 g switches to the label's other column", b.joined(separator: ", "))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Serving ('")).firstMatch.tap(); settle()
        let name = app.textFields["e.g. Protein shake"].firstMatch
        if name.waitForExistence(timeout: 5) { name.tap(); name.typeText("Test wafers") }
        app.navigationBars.buttons["Save"].firstMatch.tap()
        check(app.navigationBars.buttons["Add"].firstMatch.waitForExistence(timeout: 10), "saving goes on to its amount")
        check(look(app).text("Test wafers") != nil, "it's the food from the label")
        shot(app, "label-amount")
        app.terminate()

        let bad = launch(["-tab", "diary", "-sheet", "add", "-labelphoto", none])
        check(bad.staticTexts["Couldn't read this label"].firstMatch.waitForExistence(timeout: 40), "a photo with no label says it couldn't be read")
        let ways = ["Take another photo", "Choose a photo", "Type it in"].filter { bad.buttons[$0].firstMatch.exists }
        check(ways.count == 3, "and offers another try", ways.joined(separator: ", "))
        shot(bad, "label-none")
        bad.terminate()
    } }
}
