import Foundation
import Security
import UIKit

/// The foods on a photographed plate, as the engine matched them to the food list (engine/src/15-plate.js).
struct PlateAnswer: Decodable, Sendable {
    struct Food: Decodable, Sendable {
        let name: String        // what Gemini called it
        let find: String        // the words to look it up by
        let grams: Double
        let sure: String        // yes, maybe or no
        let weighed: Bool       // read off a kitchen scale in the photo
        let x: Double?          // where it is in the photo, 0 to 1000
        let y: Double?
        let found: Bool
        let hits: [PlateHit]    // the food, then others it could be
    }
    let ok: Bool
    let items: [Food]
}

/// A food from the list at an amount. per: what one of its unit holds (calories, protein, carbs, fat).
struct PlateHit: Decodable, Hashable, Sendable {
    let id: String
    let name: String
    let kind: String
    let qty: Double
    let unit: String
    let step: Double
    let per: [Double]
}

/// Google's Gemini, which looks at plate photos. Everyone uses a free key of their own: to share one, Google
/// wants proof from Apple that the app is genuine, which an app installed with AltStore can't give, and a key inside
/// the app could be taken out of it. The key stays in this iPhone's Keychain.
/// Nothing is sent until you've read where photos go and turned it on (PlateSetup).
enum PlateAI {
    enum Trouble: Error { case offline, limit, key, region, busy, unreadable }

    /// The best free model first. Each has a daily limit of its own, so the second carries on when the first runs out.
    private static let models = ["gemini-3.8-flash", "gemini-3.5-flash-lite"]
    private static let base = "https://generativelanguage.googleapis.com/v1beta/models/"
    static let keyPage = URL(string: "https://aistudio.google.com/apikey")!

    // MARK: Turned on or off

    private static let onKey = "plateOn"
    /// On, with a key. (The Keychain outlives a deleted app, so the switch is kept apart: a new install asks again.)
    static var isOn: Bool { testAnswer != nil || (UserDefaults.standard.bool(forKey: onKey) && key != nil) }
    static func turnOn(_ k: String) { key = k; UserDefaults.standard.set(key != nil, forKey: onKey) }
    static func turnOff() { key = nil; UserDefaults.standard.set(false, forKey: onKey) }

    private static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.setpoint.plate", kSecAttrAccount as String: "key"] }
    private static var key: String? {
        get {
            var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let d = newValue?.data(using: .utf8), !d.isEmpty else { return }
            var q = query; q[kSecValueData as String] = d; q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }
    }

    // MARK: Asking

    /// Whether Google accepts this key (asks about the model only: no photo, and it doesn't use up the daily limit).
    static func check(_ k: String) async throws {
        var r = URLRequest(url: URL(string: base + models[0])!, timeoutInterval: 20)
        r.setValue(k, forHTTPHeaderField: "x-goog-api-key")
        let (d, status) = try await send(r)
        if status == 400 || status == 401 || status == 403 { throw trouble(d, status) }
        if status >= 500 { throw Trouble.busy }
    }

    /// What's on the plate. note: what you said about the photo.
    static func look(_ photo: UIImage, note: String, engine: Engine) async throws -> [PlateAnswer.Food] {
        if let f = testAnswer { return try await test(f, engine) }
        guard isOn, let key else { throw Trouble.key }
        let body = await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let ask = await engine.plateAsk(note), let jpeg = small(photo) else { return nil }
            return ask.replacingOccurrences(of: "@PHOTO@", with: jpeg.base64EncodedString()).data(using: .utf8)
        }.value
        guard let body else { throw Trouble.unreadable }
        var last = Trouble.busy
        for m in models {
            try Task.checkCancellation()
            var r = URLRequest(url: URL(string: base + m + ":generateContent")!, timeoutInterval: 60)
            r.httpMethod = "POST"
            r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = body
            let (d, status) = try await send(r)
            if status == 200 {
                if let a = await engine.plateRead(String(decoding: d, as: UTF8.self)), a.ok { return a.items }
                last = .unreadable
                continue
            }
            let t = trouble(d, status)
            if case .key = t { throw t }
            if case .region = t { throw t }
            // the limit is what to say when both have run out; a busy second model doesn't hide it
            if case .limit = last { continue }
            last = t
        }
        throw last
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral // keeps nothing: no cookies, no cache
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    private static func send(_ r: URLRequest) async throws -> (Data, Int) {
        do {
            let (d, resp) = try await session.data(for: r)
            return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw Trouble.busy
            default: throw Trouble.offline
            }
        }
    }

    /// What went wrong, from Google's answer.
    private static func trouble(_ d: Data, _ status: Int) -> Trouble {
        let e = JSONValue.parse(String(decoding: d, as: UTF8.self))?["error"]
        let text = String(decoding: d.prefix(4000), as: UTF8.self)
        if text.contains("API_KEY") || status == 401 || status == 403 { return .key }
        if e?["status"]?.string == "FAILED_PRECONDITION" { return .region } // "User location is not supported"
        if status == 429 { return text.contains("PerMinute") && !text.contains("PerDay") ? .busy : .limit }
        return .busy
    }

    /// The photo, small enough to send quickly and big enough to tell rice from bulgur. Drawing it again also leaves
    /// behind everything stored with it (where and when it was taken).
    nonisolated static func small(_ photo: UIImage, side: CGFloat = 1536) -> Data? {
        let k = min(1, side / max(photo.size.width, photo.size.height, 1))
        let size = CGSize(width: (photo.size.width * k).rounded(), height: (photo.size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.8) { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
    }

    // MARK: The UI tests (no camera, no key, no internet)

    /// -plateanswer: a file with an answer written out, or the trouble to pretend (offline, limit, key).
    private static var testAnswer: String? { ProcessInfo.processInfo.arguments.contains("-uitest") ? UserDefaults.standard.string(forKey: "plateanswer") : nil }
    private static func test(_ f: String, _ engine: Engine) async throws -> [PlateAnswer.Food] {
        switch f {
        case "offline": throw Trouble.offline
        case "limit": throw Trouble.limit
        case "key": throw Trouble.key
        default:
            guard let s = try? String(contentsOfFile: f, encoding: .utf8), let a = await engine.plateRead(s), a.ok else { throw Trouble.unreadable }
            return a.items
        }
    }
}
