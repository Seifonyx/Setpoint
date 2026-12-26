import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

/// One line of text on a label, with its place: the middle of its left and right ends and its height, y going down.
struct LabelLine: Codable, Sendable, Equatable { let t: String; let x1, y1, x2, y2, h: Double }

/// What a label says, worked out by the engine from its lines (engine/src/15-label.js). A blank means the label doesn't
/// say or it couldn't be read; `check` names the numbers that don't add up.
struct LabelRead: Decodable, Sendable, Equatable {
    struct Column: Decodable, Sendable, Equatable {
        let kcal, p, c, f: Double?
        let n: [String: Double]
        let check: [String]
        let g: Double?
        let unit: String
    }
    let serving: Column?
    let hundred: Column?
    let use: String?
    let found: Int      // how many of calories, protein, carbs and fat
    let sure: Bool      // all four, and they agree with each other
    let known: Bool?    // whether it says what the numbers are for (a serving, 100 g)
    var main: Column? { use == "hundred" ? hundred : serving }
}

/// Reads the text on a photo with the iPhone's own reader (on this phone, nothing uploaded). It works away from the main
/// thread and waits for each answer in place: no callbacks, which iOS calls on threads of its own (Swift stops an app
/// whose screen code is called there, and that was the crash after photographing a label).
enum LabelOCR {
    /// Where the reading happens, one photo at a time. Not in a `Task.detached`: Swift's tasks share a few threads, the
    /// iPhone's reader needs one of them for itself, and two readings waiting on them at once waited forever.
    private static let desk = DispatchQueue(label: "app.setpoint.label", qos: .userInitiated)
    private static func atDesk<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in desk.async { c.resume(returning: work()) } }
    }

    /// Reads the photo until the label is sure: as it is, then in Arabic, then the label's part enlarged and
    /// sharpened, then turned on its side. `judge` works out what the readings so far say. Gives the best answer and
    /// the photo cut to the label.
    static func read(_ photo: UIImage, judge: @Sendable ([[LabelLine]]) async -> LabelRead?) async -> (LabelRead?, UIImage) {
        guard let upright = await atDesk({ Self.upright(photo) }) else { return (nil, photo) }
        var passes: [[LabelLine]] = [], best: LabelRead?, area: CGRect?
        for step in Step.allCases {
            if Task.isCancelled { break }
            // turned on its side only when almost nothing made sense
            if step.turned, (best?.found ?? 0) >= 2 { break }
            let box = area
            let lines = await atDesk { Self.lines(upright, step, area: box) }
            guard !lines.isEmpty else { continue }
            if area == nil, !step.turned { area = Self.bounds(lines, in: upright) }
            passes.append(lines)
            // a turned photo is another picture: its lines are judged alone
            let r = await judge(step.turned ? [lines] : passes)
            if let r, r.found > (best?.found ?? 0) || (r.found == best?.found && (r.sure || best?.sure != true)) { best = r }
            if best?.sure == true { break }
        }
        let cut = area.flatMap { upright.cropping(to: $0) }.map { UIImage(cgImage: $0) }
        return (best, cut ?? UIImage(cgImage: upright))
    }

    enum Step: CaseIterable, Sendable {
        case plain, arabic, sharp, sharpArabic, left, right
        var turned: Bool { self == .left || self == .right }
        var arabic: Bool { self == .arabic || self == .sharpArabic }
        var orientation: CGImagePropertyOrientation { switch self { case .left: .left; case .right: .right; default: .up } }
    }

    /// The number of the barcode in a photo: the kinds food has, at any angle. Tried smaller too, which reads a blurry one,
    /// then with iOS's older readers (the newest doesn't run everywhere: not on the build server's simulator).
    static func barcode(_ photo: UIImage) async -> String? {
        await atDesk {
            let images = [4000.0, 1400].compactMap { Self.upright(photo, most: $0) }
            for revision in VNDetectBarcodesRequest.supportedRevisions.sorted(by: >) {
                for image in images {
                    let request = VNDetectBarcodesRequest()
                    request.revision = revision
                    request.symbologies = [.ean13, .ean8, .upce, .code128]
                    do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { break }
                    // the biggest, if there's more than one: a shelf behind the product has barcodes too
                    let all = (request.results ?? []).sorted { $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height }
                    if let code = all.compactMap(\.payloadStringValue).first(where: { $0.count >= 8 && $0.allSatisfy(\.isNumber) }) { return code }
                }
            }
            return nil
        }
    }

    /// The photo the right way up, at most 4000 pixels a side.
    static func upright(_ photo: UIImage, most: CGFloat = 4000) -> CGImage? {
        let w = photo.size.width * photo.scale, h = photo.size.height * photo.scale
        guard w >= 1, h >= 1 else { return nil }
        let k = min(1, most / max(w, h))
        if k == 1, photo.imageOrientation == .up, let cg = photo.cgImage { return cg }
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; f.preferredRange = .standard
        let size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }

    /// One reading of the photo: each line of text and where it is, in the photo's pixels.
    static func lines(_ photo: CGImage, _ step: Step, area: CGRect?) -> [LabelLine] {
        var image = photo, origin = CGPoint.zero, zoom = 1.0
        if step == .sharp || step == .sharpArabic {
            let box = area ?? CGRect(x: 0, y: 0, width: photo.width, height: photo.height)
            zoom = min(3, max(1, 2600 / max(box.width, box.height)))
            guard let s = sharpened(photo, box, zoom) else { return [] }
            image = s; origin = box.origin
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false // it "corrects" numbers into words
        let can = (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
        if step.arabic {
            guard let ar = can.first(where: { $0.hasPrefix("ar") }) else { return [] }
            request.recognitionLanguages = [ar, "en-US"]
        } else { request.recognitionLanguages = ["en-US"] }
        guard (try? VNImageRequestHandler(cgImage: image, orientation: step.orientation).perform([request])) != nil else { return [] }
        let turned = step.turned, w = Double(turned ? image.height : image.width), h = Double(turned ? image.width : image.height)
        return (request.results ?? []).compactMap { o in
            guard let t = o.topCandidates(1).first?.string else { return nil }
            func at(_ a: CGPoint, _ b: CGPoint) -> (Double, Double) {
                let mx: Double = (a.x + b.x) / 2, my: Double = 1 - (a.y + b.y) / 2
                return (mx * w / zoom + origin.x, my * h / zoom + origin.y)
            }
            let l = at(o.topLeft, o.bottomLeft), r = at(o.topRight, o.bottomRight)
            let dx: Double = (o.topLeft.x - o.bottomLeft.x) * w, dy: Double = (o.topLeft.y - o.bottomLeft.y) * h
            let tall: Double = hypot(dx, dy) / zoom
            return LabelLine(t: t, x1: l.0, y1: l.1, x2: r.0, y2: r.1, h: tall)
        }
    }

    /// The part of the photo with the text in it, with a little room around it.
    static func bounds(_ lines: [LabelLine], in photo: CGImage) -> CGRect? {
        let all = CGRect(x: 0, y: 0, width: photo.width, height: photo.height)
        guard lines.count > 2 else { return nil }
        // (in small steps: as one expression the compiler gave up on it)
        var left = Double.infinity, right = -Double.infinity, top = Double.infinity, bottom = -Double.infinity
        for l in lines {
            let half: Double = l.h / 2
            left = min(left, l.x1, l.x2); right = max(right, l.x1, l.x2)
            top = min(top, l.y1 - half, l.y2 - half); bottom = max(bottom, l.y1 + half, l.y2 + half)
        }
        let r = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        let dx: CGFloat = r.width * 0.04 + 12, dy: CGFloat = r.height * 0.04 + 12
        let box = r.insetBy(dx: -dx, dy: -dy).intersection(all).integral
        return box.width > 40 && box.height > 40 ? box : nil
    }

    /// Part of the photo enlarged, in gray, with shadows evened out and edges sharpened: small, faint or glossy print.
    private static func sharpened(_ photo: CGImage, _ box: CGRect, _ zoom: Double) -> CGImage? {
        guard let cut = photo.cropping(to: box) else { return nil }
        var i = CIImage(cgImage: cut)
        if zoom > 1.01 {
            let s = CIFilter.lanczosScaleTransform(); s.inputImage = i; s.scale = Float(zoom); s.aspectRatio = 1
            i = s.outputImage ?? i
        }
        let light = CIFilter.highlightShadowAdjust(); light.inputImage = i; light.shadowAmount = 0.6; light.highlightAmount = 0.6
        i = light.outputImage ?? i
        let gray = CIFilter.colorControls(); gray.inputImage = i; gray.saturation = 0; gray.contrast = 1.35; gray.brightness = 0
        i = gray.outputImage ?? i
        let edge = CIFilter.unsharpMask(); edge.inputImage = i; edge.radius = 2.5; edge.intensity = 0.8
        i = edge.outputImage ?? i
        return CIContext().createCGImage(i, from: CGRect(x: 0, y: 0, width: (box.width * zoom).rounded(.down), height: (box.height * zoom).rounded(.down)))
    }
}
