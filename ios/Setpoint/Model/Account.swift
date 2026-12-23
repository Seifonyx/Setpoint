import Foundation
import Observation
import CryptoKit
import Security
import Network

/// Your Setpoint account: the same Firebase account and cloud save as the web app, so both stay in step.
/// Sign-in uses Firebase's REST API; the save lives at users/{uid}/setpoint/state with the food log in monthly
/// pieces under it (…/state/food/YYYY-MM), exactly as the web app writes it. Merging uses the web app's own code.
@MainActor
@Observable
final class Account {
    struct Session: Codable, Sendable {
        var uid: String
        var email: String
        var idToken: String
        var refreshToken: String
        var expires: Date
        var verified: Bool
        var password: Bool
    }

    private(set) var session: Session?
    private(set) var busy = false
    private(set) var failed = false
    var signedIn: Bool { session != nil }
    /// Saving to your account happens out of sight (like the big apps), retrying by itself. This is only true when
    /// changes have kept failing to reach your account (offline for a while, say): the one time it's worth saying so.
    private(set) var failures = 0
    var stuck: Bool { signedIn && failures >= 2 && unsaved }
    /// Changes on this iPhone that haven't reached your account yet.
    var unsaved: Bool { store?.syncValue("dirty")?.bool == true }

    @ObservationIgnored private weak var store: Store?
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private let network = NWPathMonitor()

    static let shared = Account(store: Store.shared)

    init(store: Store) {
        self.store = store
        session = ProcessInfo.processInfo.arguments.contains("-demo") ? nil : Keychain.load() // screenshots never sync
        store.signedIn = session != nil
        store.onDirty = { [weak self] in self?.schedulePush() }
        // back online with changes waiting: save them straight away
        network.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in if let self, self.signedIn, self.unsaved, self.failures > 0 { await self.syncNow() } }
        }
        network.start(queue: DispatchQueue(label: "setpoint.network"))
    }

    // MARK: Signing in

    func signIn(email: String, password: String) async throws {
        let r = try await Auth.post("accounts:signInWithPassword", ["email": email, "password": password, "returnSecureToken": true])
        try await adopt(r)
    }
    func signUp(email: String, password: String) async throws {
        let r = try await Auth.post("accounts:signUp", ["email": email, "password": password, "returnSecureToken": true])
        try await adopt(r)
        if let t = session?.idToken { _ = try? await Auth.post("accounts:sendOobCode", ["requestType": "VERIFY_EMAIL", "idToken": t]) }
    }
    func resetPassword(email: String) async throws {
        _ = try await Auth.post("accounts:sendOobCode", ["requestType": "PASSWORD_RESET", "email": email])
    }
    func sendVerification() async throws {
        guard let s = try await validSession() else { return }
        _ = try await Auth.post("accounts:sendOobCode", ["requestType": "VERIFY_EMAIL", "idToken": s.idToken])
    }
    /// Google, entirely inside the app: Google's own sign-in page in a secure sheet, the way Google's iPhone sign-in
    /// works (OAuth with PKCE, the iPhone app's own Google client), then Firebase signs you in with Google's answer.
    func finishGoogle(_ back: URL, _ req: Google.Request) async throws {
        let q = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ k: String) -> String? { q.first { $0.name == k }?.value }
        if let e = item("error") {
            if e == "access_denied" { throw AuthError.message(String(localized: "Sign-in was cancelled.")) }
            throw AuthError.message(String(localized: "Couldn't sign in with Google. Try again."))
        }
        guard item("state") == req.state, let code = item("code") else { throw AuthError.message(String(localized: "Couldn't sign in with Google. Try again.")) }
        let idToken = try await Google.exchange(code, verifier: req.verifier)
        let r = try await Auth.post("accounts:signInWithIdp", [
            "postBody": "id_token=\(idToken)&providerId=google.com", "requestUri": "http://localhost",
            "returnSecureToken": true, "returnIdpCredential": true,
        ])
        try await adopt(r)
    }

    static let lastUser = "lastAccount"

    func signOut() {
        pushTask?.cancel(); retryTask?.cancel(); failures = 0
        Keychain.save(nil)
        session = nil
        store?.signedIn = false
        store?.setSync { $0 = [:] }
    }

    private func adopt(_ r: [String: Any]) async throws {
        guard let id = r["idToken"] as? String, let rt = r["refreshToken"] as? String, let uid = r["localId"] as? String else { throw AuthError.message(String(localized: "Couldn't sign in. Try again.")) }
        let exp = Date().addingTimeInterval(Double(r["expiresIn"] as? String ?? "3600") ?? 3600)
        let info = (try? await Auth.lookup(id)) ?? (email: r["email"] as? String ?? "", verified: false, password: true)
        try await begin(Session(uid: uid, email: info.email, idToken: id, refreshToken: rt, expires: exp, verified: info.verified, password: info.password))
    }
    private func begin(_ s: Session) async throws {
        guard let store else { return }
        // The data on this iPhone belongs to the last account that used it. A different account starts clean
        // (the other one's log is in its own account), so two people's data never mix. Data from before accounts
        // were needed (no last account) is kept and joins the account that signs in.
        if let last = UserDefaults.standard.string(forKey: Self.lastUser), last != s.uid { store.eraseAll() }
        UserDefaults.standard.set(s.uid, forKey: Self.lastUser)
        let fresh = store.syncValue("uid")?.string != s.uid // first time this account syncs on this iPhone
        session = s
        Keychain.save(s)
        store.signedIn = true
        store.setSync { $0["uid"] = .string(s.uid); $0["email"] = .string(s.email) }
        store.startWatching()
        await pull(fresh: fresh)
        arrived += 1 // the account's data is here (or couldn't be fetched): now it's safe to judge whether it's new
    }
    /// Goes up each time a sign-in has finished bringing the account's data over.
    private(set) var arrived = 0

    /// Refreshes the sign-in when it's about to run out (it lasts an hour).
    private func validSession() async throws -> Session? {
        guard var s = session else { return nil }
        if s.expires > Date().addingTimeInterval(60) { return s }
        do {
            let t = try await Auth.refresh(s.refreshToken)
            s.idToken = t.idToken; s.refreshToken = t.refreshToken; s.expires = t.expires
            if let info = try? await Auth.lookup(t.idToken) { s.verified = info.verified; s.email = info.email }
            session = s; Keychain.save(s)
            return s
        } catch AuthError.signedOut {
            signOut(); return nil
        }
    }
    /// Checks again whether your email has been verified.
    func refreshAccount() async {
        guard var s = session, let fresh = try? await validSession(), let info = try? await Auth.lookup(fresh.idToken) else { return }
        s = fresh; s.verified = info.verified; session = s; Keychain.save(s)
    }

    // MARK: Sync (the web app's pull and push, step for step)

    var lastSync: Date? { store?.syncValue("lastSync")?.number.map { Date(timeIntervalSince1970: $0 / 1000) } }

    private var sentKey: String { "setpoint-months-\(session?.uid ?? "")" }
    /// What each food month looked like when this iPhone last uploaded it. nil = this iPhone hasn't synced months yet.
    private var sentMonths: [String: String]? {
        get { UserDefaults.standard.dictionary(forKey: sentKey) as? [String: String] }
        set { UserDefaults.standard.set(newValue, forKey: sentKey) }
    }

    /// After a failed save: try again by itself, waiting a little longer each time (10 s, 20 s, 40 s … up to 5 min).
    private func retryLater() {
        guard session != nil else { return }
        let wait = min(300, 10 * pow(2, Double(min(failures, 6) - 1)))
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }
    /// Before signing out: wait for any save under way, then save what's left. True when everything reached your account.
    func saveEverything() async -> Bool {
        store?.flushSave()
        pushTask?.cancel()
        var n = 0
        while running && n < 75 { try? await Task.sleep(for: .milliseconds(200)); n += 1 }
        if unsaved { await run { try await $0.push() } }
        n = 0
        while running && n < 75 { try? await Task.sleep(for: .milliseconds(200)); n += 1 }
        return !unsaved
    }

    func schedulePush() {
        guard session != nil else { return }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            await self?.run { try await $0.push() }
        }
    }
    /// Pull on open and when you come back to the app; push whatever changed here.
    func syncNow() async {
        guard let store else { return }
        if store.syncValue("dirty")?.bool == true { await run { try await $0.push() } } else { await pull(fresh: false) }
    }
    func pull(fresh: Bool) async {
        await run { try await $0.pullNow(fresh: fresh) }
        await photoSync()
    }

    /// One sync at a time; a request that comes in meanwhile runs once more afterwards.
    private func run(_ work: @escaping (Account) async throws -> Void) async {
        if running { again = true; return }
        running = true; busy = true; failed = false
        do { try await work(self); failures = 0; retryTask?.cancel() }
        catch { failed = true; failures += 1; print("Sync:", error); retryLater() }
        running = false; busy = false
        if again { again = false; schedulePush() }
    }

    private func pullNow(fresh: Bool) async throws {
        guard let store, let s = try await validSession() else { return }
        var fresh = fresh
        if sentMonths == nil { fresh = true } // first sync of monthly food on this iPhone: merge everything once
        let fs = Firestore(token: s.idToken), base = "users/\(s.uid)/setpoint/state"
        guard let main = try await fs.get(base) else {
            if sentMonths == nil { sentMonths = [:] }
            return try await push()
        }
        let cAt = main.number("updatedAt") ?? 0
        store.flushSave() // a change made a moment ago counts as not uploaded yet
        let edits = store.edits
        let localAt = store.syncValue("updatedAt")?.number ?? 0, dirty = store.syncValue("dirty")?.bool == true
        if !fresh && !dirty && cAt <= localAt { done(); return }
        let months = try await fs.list("\(base)/food").map { $0.string("data") ?? "{}" }
        let engine = Engine.shared
        let cloud = await engine.syncJoin(main.string("data") ?? "{}", months: months)
        let split = (main.number("split") ?? 0) > 0
        let took: () async throws -> Void = {
            if split { self.sentMonths = await store.monthSigs() } else { self.sentMonths = [:] }
            if !split { try await self.push() } else { self.done() }
        }
        if fresh || dirty {
            let local = await store.cloudDataText()
            if !(await engine.syncHasData(local)) {
                guard await store.applyCloud(cloud, updatedAt: cAt, edits: edits) else { return try await pullNow(fresh: fresh) }
                return try await took()
            }
            if !(await engine.syncHasData(cloud)) { if sentMonths == nil { sentMonths = [:] }; return try await push() }
            let merged = await engine.syncMerge(local: local, cloud: cloud, cloudNewer: cAt > localAt)
            // you changed something while this was under way: start again with it included
            guard await store.applyCloud(merged, updatedAt: (Date().timeIntervalSince1970 * 1000).rounded(), edits: edits) else { return try await pullNow(fresh: fresh) }
            if sentMonths == nil { sentMonths = [:] }
            return try await push()
        }
        guard await store.applyCloud(cloud, updatedAt: cAt, edits: edits) else { return try await pullNow(fresh: fresh) }
        try await took()
    }

    private func push() async throws {
        guard let store, let s = try await validSession() else { return }
        guard let sent = sentMonths else { return try await pullNow(fresh: true) } // never upload months before merging once
        let at = store.syncValue("updatedAt")?.number ?? (Date().timeIntervalSince1970 * 1000).rounded()
        let parts = await store.cloudParts()
        let sigs = parts.sigs
        let fs = Firestore(token: s.idToken), base = "users/\(s.uid)/setpoint/state"
        var writes: [(String, [String: Firestore.Value])] = [
            (base, ["app": .string("Setpoint"), "v": .int(Int64(store.schema)), "split": .int(2), "updatedAt": .int(Int64(at)), "data": .string(parts.main)])
        ]
        for (ym, text) in parts.months where sent[ym] != sigs[ym] { writes.append(("\(base)/food/\(ym)", ["updatedAt": .int(Int64(at)), "data": .string(text)])) }
        for ym in sent.keys where sigs[ym] == nil { writes.append(("\(base)/food/\(ym)", ["updatedAt": .int(Int64(at)), "data": .string("{}")])) } // emptied months
        for chunk in stride(from: 0, to: writes.count, by: 400).map({ Array(writes[$0..<min($0 + 400, writes.count)]) }) {
            try await fs.commit(chunk)
        }
        sentMonths = sigs
        let stillSame = store.syncValue("updatedAt")?.number == at
        store.setSync { s in
            s["lastSync"] = .number((Date().timeIntervalSince1970 * 1000).rounded())
            if stillSame { s["dirty"] = .bool(false) }
        }
        if !stillSame { schedulePush() } // something changed while uploading
    }

    // MARK: Deleting the account (everything in the cloud; this iPhone keeps its copy)

    func deleteAccount() async throws {
        guard let s = try await validSession() else { return }
        let fs = Firestore(token: s.idToken), base = "users/\(s.uid)/setpoint/state"
        var paths = [base, "\(base)/photomap/index"]
        if let idx = try await fs.get("\(base)/photomap/index") { paths += idx.map("items").keys.map { "\(base)/photos/\($0)" } }
        if let months = try? await fs.listNames("\(base)/food") { paths += months.map { "\(base)/food/\($0)" } }
        for chunk in stride(from: 0, to: paths.count, by: 400).map({ Array(paths[$0..<min($0 + 400, paths.count)]) }) {
            try await fs.run(chunk.map { .delete($0) })
        }
        _ = try await Auth.post("accounts:delete", ["idToken": s.idToken])
        UserDefaults.standard.removeObject(forKey: Self.lastUser) // the copy on this iPhone stays, and joins the next account
        signOut()
    }

    // MARK: Progress photos (users/{uid}/setpoint/state/photos/{id} plus an index, exactly as the web app keeps them)

    func photoSync() async {
        guard let s = try? await validSession() else { return }
        let lib = PhotoLibrary.shared; await lib.load()
        let fs = Firestore(token: s.idToken), base = "users/\(s.uid)/setpoint/state", uid = s.uid
        do {
            var idx: [String: Firestore.Value] = [:]
            let remoteDoc = try await fs.get("\(base)/photomap/index")
            let remote = remoteDoc?.map("items") ?? [:]
            for (id, m) in remote { idx[id] = Self.meta(m) }
            var changed = false, ops: [Firestore.Op] = []
            let local = Dictionary(lib.photos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let dels = PhotoLibrary.deleted
            for id in dels where local[id] == nil {
                if idx.removeValue(forKey: id) != nil { changed = true; ops.append(.delete("\(base)/photos/\(id)")) }
            }
            for p in lib.photos {
                let lu = p.u ?? p.added
                if let rm = remote[p.id] {
                    let ru = rm.number("u") ?? 0
                    if lu > ru {
                        let m = Self.meta(p); idx[p.id] = .map(m); changed = true
                        ops.append(.merge("\(base)/photos/\(p.id)", m)); lib.markSynced(p.id, uid: uid, u: lu)
                    } else if ru > lu || p.syncUid != uid {
                        lib.updateFromCloud(p.id, date: rm.string("date") ?? p.date, pose: rm.string("pose"), u: ru, uid: uid)
                    }
                } else if p.syncUid == uid {
                    lib.delete(p, remember: false) // deleted on another phone
                } else {
                    let m = Self.meta(p)
                    var f = m; f["id"] = .string(p.id); f["img"] = .string(await PhotoLibrary.cloudCopy(p.full)); f["thumb"] = .string(p.thumb)
                    try await fs.run([.set("\(base)/photos/\(p.id)", f)])
                    idx[p.id] = .map(m); changed = true; lib.markSynced(p.id, uid: uid, u: lu)
                }
            }
            for (id, m) in remote where local[id] == nil && !dels.contains(id) {
                guard let d = try await fs.get("\(base)/photos/\(id)"), let img = d.string("img") else { idx.removeValue(forKey: id); changed = true; continue }
                lib.addFromCloud(id: id, date: m.string("date") ?? d.string("date") ?? Day.today, added: m.number("added") ?? 0, pose: m.string("pose"),
                                 u: m.number("u") ?? 0, full: img, thumb: d.string("thumb") ?? img, uid: uid)
            }
            if !ops.isEmpty { try await fs.run(ops) }
            if changed { try await fs.run([.set("\(base)/photomap/index", ["items": .map(idx), "at": .int(Int64(Store.nowMs))])]) }
            PhotoLibrary.deleted = []
        } catch { print("Photo sync:", error) }
    }
    private static func meta(_ d: Firestore.Doc) -> Firestore.Value {
        .map(["u": .int(Int64(d.number("u") ?? 0)), "date": .string(d.string("date") ?? ""), "pose": d.string("pose").map { .string($0) } ?? .null, "added": .int(Int64(d.number("added") ?? 0))])
    }
    private static func meta(_ p: PhotoLibrary.Photo) -> [String: Firestore.Value] {
        ["u": .int(Int64(p.u ?? p.added)), "date": .string(p.date), "pose": p.pose.map { .string($0) } ?? .null, "added": .int(Int64(p.added))]
    }

    private func done() {
        store?.setSync { $0["lastSync"] = .number((Date().timeIntervalSince1970 * 1000).rounded()); $0["dirty"] = .bool(false) }
    }

    nonisolated static func sig(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: Firebase REST

enum AuthError: LocalizedError {
    case message(String)
    case signedOut
    var errorDescription: String? {
        switch self { case .message(let m): m; case .signedOut: String(localized: "You were signed out. Sign in again.") }
    }
}

enum Auth {
    /// The iPhone app's own key in the Firebase project ("Setpoint for iPhone"), not the website's.
    static let key = "AIzaSyClwp-Fb_6PDFDNJOdORcZ_ZatY6jkwXSY"

    static func request(_ url: URL, body: Data, type: String) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = "POST"; r.httpBody = body
        r.setValue(type, forHTTPHeaderField: "Content-Type")
        r.setValue("app.setpoint.ios", forHTTPHeaderField: "X-Ios-Bundle-Identifier") // the id it was registered with (SideStore may rename the app)
        r.timeoutInterval = 20
        return r
    }
    static func post(_ method: String, _ body: [String: Any]) async throws -> [String: Any] {
        let url = URL(string: "https://identitytoolkit.googleapis.com/v1/\(method)?key=\(key)")!
        let (data, resp) = try await send(request(url, body: try JSONSerialization.data(withJSONObject: body), type: "application/json"))
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if (resp as? HTTPURLResponse)?.statusCode ?? 0 >= 400 {
            throw AuthError.message(message(((obj["error"] as? [String: Any])?["message"] as? String) ?? ""))
        }
        return obj
    }
    static func refresh(_ token: String) async throws -> (uid: String, idToken: String, refreshToken: String, expires: Date) {
        let url = URL(string: "https://securetoken.googleapis.com/v1/token?key=\(key)")!
        let body = "grant_type=refresh_token&refresh_token=\(token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? token)"
        let (data, resp) = try await send(request(url, body: Data(body.utf8), type: "application/x-www-form-urlencoded"))
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 400 || code == 401 || code == 403 { throw AuthError.signedOut }
        guard code < 400, let id = o["id_token"] as? String, let rt = o["refresh_token"] as? String, let uid = o["user_id"] as? String else {
            throw AuthError.message(String(localized: "Couldn't reach the server. Are you offline?"))
        }
        return (uid, id, rt, Date().addingTimeInterval(Double(o["expires_in"] as? String ?? "3600") ?? 3600))
    }
    static func lookup(_ idToken: String) async throws -> (email: String, verified: Bool, password: Bool) {
        let r = try await post("accounts:lookup", ["idToken": idToken])
        let u = (r["users"] as? [[String: Any]])?.first ?? [:]
        let providers = (u["providerUserInfo"] as? [[String: Any]] ?? []).compactMap { $0["providerId"] as? String }
        return (u["email"] as? String ?? "", u["emailVerified"] as? Bool ?? false, providers.contains("password"))
    }
    static func send(_ r: URLRequest) async throws -> (Data, URLResponse) {
        do { return try await URLSession.shared.data(for: r) } catch { throw AuthError.message(String(localized: "Couldn't reach the server. Are you offline?")) }
    }
    static func message(_ code: String) -> String {
        let c = code.split(separator: " ").first.map(String.init) ?? code
        switch c {
        case "EMAIL_NOT_FOUND", "INVALID_PASSWORD", "INVALID_LOGIN_CREDENTIALS": return String(localized: "Wrong email or password.")
        case "EMAIL_EXISTS": return String(localized: "There's already an account with this email. Sign in instead.")
        case "WEAK_PASSWORD": return String(localized: "Use at least 6 characters for the password.")
        case "INVALID_EMAIL", "MISSING_EMAIL": return String(localized: "That email doesn't look right.")
        case "MISSING_PASSWORD": return String(localized: "Enter your password.")
        case "TOO_MANY_ATTEMPTS_TRY_LATER": return String(localized: "Too many tries. Wait a bit.")
        case "USER_DISABLED": return String(localized: "This account has been turned off.")
        default: return String(localized: "Couldn't sign in. Try again.")
        }
    }
}

/// Google sign-in without the website: the iPhone app's own Google client (made for it in the Firebase project).
enum Google {
    static let client = "813690688684-gn1dobqsnfc2qbo87svefqqei6l4u6bc.apps.googleusercontent.com"
    static let scheme = "com.googleusercontent.apps.813690688684-gn1dobqsnfc2qbo87svefqqei6l4u6bc"
    static var redirect: String { scheme + ":/oauth2redirect" }

    struct Request: Sendable { let url: URL; let verifier: String; let state: String }
    /// A fresh sign-in: the page to open, plus the secret it's tied to (PKCE) and a check that the answer is ours.
    static func request() -> Request {
        let verifier = random(48), state = random(16)
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            .init(name: "client_id", value: client), .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"), .init(name: "scope", value: "openid email profile"),
            .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state), .init(name: "prompt", value: "select_account"),
        ]
        return Request(url: c.url!, verifier: verifier, state: state)
    }
    /// Google's answer (a one-time code) for the sign-in token Firebase takes.
    static func exchange(_ code: String, verifier: String) async throws -> String {
        var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        r.httpMethod = "POST"; r.timeoutInterval = 20
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let form: [(String, String)] = [("code", code), ("client_id", client), ("redirect_uri", redirect),
                                        ("grant_type", "authorization_code"), ("code_verifier", verifier)]
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        r.httpBody = Data(form.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.1)" }.joined(separator: "&").utf8)
        let (data, resp) = try await Auth.send(r)
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode ?? 0 < 400, let token = o["id_token"] as? String else {
            throw AuthError.message(String(localized: "Couldn't sign in with Google. Try again."))
        }
        return token
    }
    private static func random(_ n: Int) -> String {
        var b = [UInt8](repeating: 0, count: n)
        _ = SecRandomCopyBytes(kSecRandomDefault, n, &b)
        return base64url(Data(b))
    }
    private static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// Just enough of Firestore's REST API: read a document, list a collection, write several documents at once.
private struct Firestore {
    let token: String
    static let root = "projects/setpoint-tracker/databases/(default)/documents"

    indirect enum Value {
        case string(String), int(Int64), null, map([String: Value])
        var json: [String: Any] {
            switch self {
            case .string(let s): ["stringValue": s]
            case .int(let i): ["integerValue": String(i)]
            case .null: ["nullValue": NSNull()]
            case .map(let m): ["mapValue": ["fields": m.mapValues { $0.json }]]
            }
        }
    }
    enum Op {
        case set(String, [String: Value])
        case merge(String, [String: Value])
        case delete(String)
    }
    struct Doc {
        let fields: [String: Any]
        func string(_ k: String) -> String? { (fields[k] as? [String: Any])?["stringValue"] as? String }
        func number(_ k: String) -> Double? {
            guard let f = fields[k] as? [String: Any] else { return nil }
            if let s = f["integerValue"] as? String { return Double(s) }
            if let d = f["doubleValue"] as? Double { return d }
            return f["integerValue"] as? Double
        }
        func map(_ k: String) -> [String: Doc] {
            let m = ((fields[k] as? [String: Any])?["mapValue"] as? [String: Any])?["fields"] as? [String: Any] ?? [:]
            return m.compactMapValues { v in ((v as? [String: Any])?["mapValue"] as? [String: Any]).map { Doc(fields: $0["fields"] as? [String: Any] ?? [:]) } }
        }
    }

    private func url(_ path: String, _ query: String = "") -> URL {
        URL(string: "https://firestore.googleapis.com/v1/\(Self.root)/\(path)\(query)")!
    }
    private func send(_ r: URLRequest) async throws -> (Data, Int) {
        var r = r
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.timeoutInterval = 30
        let (d, resp) = try await URLSession.shared.data(for: r)
        return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }
    func get(_ path: String) async throws -> Doc? {
        let (d, code) = try await send(URLRequest(url: url(path)))
        if code == 404 { return nil }
        guard code < 400, let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw AuthError.message("Firestore \(code)") }
        return Doc(fields: o["fields"] as? [String: Any] ?? [:])
    }
    func list(_ path: String) async throws -> [Doc] {
        var out: [Doc] = [], page: String? = nil
        repeat {
            let q = "?pageSize=300" + (page.map { "&pageToken=\($0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0)" } ?? "")
            let (d, code) = try await send(URLRequest(url: url(path, q)))
            guard code < 400, let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw AuthError.message("Firestore \(code)") }
            out += (o["documents"] as? [[String: Any]] ?? []).map { Doc(fields: $0["fields"] as? [String: Any] ?? [:]) }
            page = o["nextPageToken"] as? String
        } while page != nil
        return out
    }
    /// The document ids in a collection (without reading their contents).
    func listNames(_ path: String) async throws -> [String] {
        var out: [String] = [], page: String? = nil
        repeat {
            let q = "?pageSize=300&mask.fieldPaths=updatedAt" + (page.map { "&pageToken=\($0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0)" } ?? "")
            let (d, code) = try await send(URLRequest(url: url(path, q)))
            guard code < 400, let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw AuthError.message("Firestore \(code)") }
            out += (o["documents"] as? [[String: Any]] ?? []).compactMap { ($0["name"] as? String)?.split(separator: "/").last.map(String.init) }
            page = o["nextPageToken"] as? String
        } while page != nil
        return out
    }
    func commit(_ writes: [(String, [String: Value])]) async throws { try await run(writes.map { .set($0.0, $0.1) }) }
    func run(_ ops: [Op]) async throws {
        var r = URLRequest(url: URL(string: "https://firestore.googleapis.com/v1/\(Self.root.replacingOccurrences(of: "/documents", with: ""))/documents:commit")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["writes": ops.map { op -> [String: Any] in
            switch op {
            case .set(let path, let fields): return ["update": ["name": "\(Self.root)/\(path)", "fields": fields.mapValues { $0.json }]]
            case .merge(let path, let fields): return ["update": ["name": "\(Self.root)/\(path)", "fields": fields.mapValues { $0.json }], "updateMask": ["fieldPaths": Array(fields.keys)]]
            case .delete(let path): return ["delete": "\(Self.root)/\(path)"]
            }
        }]
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (d, code) = try await send(r)
        guard code < 400 else { throw AuthError.message("Firestore \(code): \(String(decoding: d.prefix(300), as: UTF8.self))") }
    }
}

// MARK: Keychain (the sign-in stays on this iPhone only)

private enum Keychain {
    static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.setpoint.account", kSecAttrAccount as String: "session"] }
    static func load() -> Account.Session? {
        var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(Account.Session.self, from: d)
    }
    static func save(_ s: Account.Session?) {
        SecItemDelete(query as CFDictionary)
        guard let s, let d = try? JSONEncoder().encode(s) else { return }
        var q = query; q[kSecValueData as String] = d; q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}
