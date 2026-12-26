import UIKit
import XCTest

/// The number is read from photos of a barcode (tilted, and on its side), and a photo without one gives nothing. No app
/// is opened: the reader is built into the tests.
final class BarcodePhotos: UITest {
    @MainActor func test() async { await checks {
        for (name, want) in [("barcode", "6229999000172"), ("barcode-side", "6229999000172"), ("label-none", nil as String?)] {
            guard let p = Bundle(for: UITest.self).path(forResource: name, ofType: "jpg"), let image = UIImage(contentsOfFile: p) else { self.check(false, "the photo \(name) is in the tests"); continue }
            let t = Date(), got = await LabelOCR.barcode(image)
            self.note("\(name): \(got ?? "nothing") in \(String(format: "%.1f s", Date().timeIntervalSince(t)))")
            self.check(got == want, want == nil ? "\(name): no barcode, no number" : "\(name): its number is read", got ?? "nothing")
        }
    } }
}

extension UITest {
    func testPhoto(_ name: String) -> String { Bundle(for: UITest.self).path(forResource: name, ofType: "jpg") ?? "" }
    /// Add food's camera menu, then one of its ways in.
    @MainActor func openCamera(_ app: XCUIApplication, _ way: String) -> Bool {
        let cam = app.buttons["Camera"].firstMatch
        guard cam.waitForExistence(timeout: 30) else { return false }
        cam.tap()
        let b = app.buttons[way].firstMatch
        guard b.waitForExistence(timeout: 8) else { return false }
        b.tap(); return true
    }
}

/// The label camera: photos beside the shutter; a photo taken is shown first, to use or take again, and then it's read.
/// Snap your plate has the same camera, and a chosen photo goes straight on to its foods.
final class CameraPhotos: UITest {
    @MainActor func test() { checks {
        var app = launch(["-tab", "diary", "-sheet", "add", "-camera", testPhoto("label-us-straight")])
        guard openCamera(app, "Scan a nutrition label") else { check(false, "the label camera opens"); shot(app, "camera-label"); return }
        let shutter = app.buttons["camera-shutter"].firstMatch
        check(shutter.waitForExistence(timeout: 10) && app.buttons["camera-photos"].firstMatch.exists, "the label camera has its shutter and your photos")
        settle(1); shot(app, "camera-label")
        shutter.tap()
        let use = app.buttons["Use photo"].firstMatch
        check(use.waitForExistence(timeout: 5) && app.buttons["Retake"].firstMatch.exists, "a photo taken can be used or taken again")
        shot(app, "camera-taken")
        guard use.exists else { return }
        use.tap()
        check(el(app, "label-sure").waitForExistence(timeout: 40), "used, it's read")
        app.terminate()

        let answer = plateAnswer(plateFood("Koshari", "koshari", 252, [150, 5, 27, 3], x: 500, y: 400, more: ",\"sure\":\"yes\",\"weighed\":false"))
        app = launch(["-tab", "diary", "-sheet", "add", "-camera", platePhoto, "-choosephoto", platePhoto, "-plateanswer", answer])
        guard openCamera(app, "Snap your plate") else { check(false, "the plate camera opens"); return }
        let photos = app.buttons["camera-photos"].firstMatch
        check(photos.waitForExistence(timeout: 10), "Snap your plate has your photos too")
        settle(1); shot(app, "camera-plate")
        photos.tap()
        check(app.buttons["plate-add"].firstMatch.waitForExistence(timeout: 20), "a chosen photo goes straight to its foods")
        app.terminate()
    } }
}

/// A barcode from a chosen photo is looked up like a scanned one, and a photo without one says so.
final class BarcodeFromPhoto: UITest {
    @MainActor func test() { checks {
        var app = launch(["-tab", "diary", "-sheet", "add", "-choosephoto", testPhoto("barcode")])
        guard openCamera(app, "Scan barcode") else { check(false, "the barcode page opens"); return }
        let choose = app.buttons["camera-photos"].firstMatch
        check(choose.waitForExistence(timeout: 10), "the barcode page has your photos")
        settle(1); shot(app, "camera-barcode")
        choose.tap()
        // a made-up number: no product has it (or this Mac couldn't reach the list)
        let alert = app.alerts.firstMatch, asked = alert.waitForExistence(timeout: 25), title = asked ? label(alert) ?? "" : "no answer"
        shot(app, "camera-barcode-read")
        check(asked && (title == "Product not found" || title.hasPrefix("Couldn't reach")), "its number is looked up", title)
        app.terminate()

        app = launch(["-tab", "diary", "-sheet", "add", "-choosephoto", testPhoto("label-none")])
        guard openCamera(app, "Scan barcode") else { check(false, "the barcode page opens again"); return }
        _ = choose.waitForExistence(timeout: 10); choose.tap()
        check(app.alerts["No barcode in this photo"].firstMatch.waitForExistence(timeout: 20), "a photo with no barcode says so")
        shot(app, "camera-barcode-none")
        app.terminate()
    } }
}

extension UITest {
    /// Presses your photos on a camera page: iOS's own library opens over it and stays. Returns a photo to choose.
    @MainActor func openLibrary(_ app: XCUIApplication, _ what: String) -> CGRect? {
        let choose = app.buttons["camera-photos"].firstMatch
        guard choose.waitForExistence(timeout: 10) else { check(false, "\(what) has your photos"); return nil }
        choose.tap()
        let photo = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Photo, '")).firstMatch
        let there = photo.waitForExistence(timeout: 20)
        settle(1.5) // it used to open and close again at once
        let screen = app.frame, photos = look(app).items.filter { $0.label.hasPrefix("Photo, ") && screen.contains($0.frame) && $0.frame.width > 20 }.map(\.frame)
        check(there && !photos.isEmpty, "\(what) opens your photos, and they stay open")
        return photos.first
    }
}

/// With no camera (this simulator), the label camera still offers your photos: iOS's own library opens, and a photo
/// chosen in it is read. (Opening it made iOS build the camera page again, which closed it.)
final class LibraryOpens: UITest {
    @MainActor func test() { checks {
        let app = launch(["-tab", "diary", "-sheet", "add"])
        guard openCamera(app, "Scan a nutrition label") else { check(false, "the label camera opens with no camera"); return }
        check(app.staticTexts["Camera not available"].firstMatch.waitForExistence(timeout: 10), "with no camera, it says so")
        shot(app, "camera-none")
        guard let photo = openLibrary(app, "the label camera") else { shot(app, "camera-library"); return }
        shot(app, "camera-library")
        point(app, photo).tap()
        // iOS's sample photos have no label in them
        let again = app.buttons["Take another photo"].firstMatch
        check(again.waitForExistence(timeout: 40), "a chosen photo goes on to be read")
        shot(app, "camera-chosen")
        guard again.exists else { return }
        again.tap()
        _ = openLibrary(app, "the camera to try again")
        app.terminate()
    } }
}

/// Scan barcode opens your photos too, from the Diary's Add food and from Add food inside another page (a saved day).
final class LibraryForBarcode: UITest {
    @MainActor func test() { checks {
        var app = launch(["-tab", "diary", "-sheet", "add"])
        guard openCamera(app, "Scan barcode") else { check(false, "the barcode page opens"); return }
        _ = openLibrary(app, "the barcode page")
        app.terminate()

        app = launch(["-tab", "foods", "-open", "newday"])
        let add = el(app, "day-add-breakfast")
        guard add.waitForExistence(timeout: 20) else { check(false, "a new day opens"); return }
        add.tap()
        guard openCamera(app, "Scan barcode") else { check(false, "the barcode page opens in a saved day"); return }
        _ = openLibrary(app, "in a saved day, it")
        shot(app, "camera-day")
        app.terminate()
    } }
}
