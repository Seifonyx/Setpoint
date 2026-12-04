import XCTest

/// Pictures of every screen (ci/shots.txt), shared out between eight tests so the test simulators take them at the
/// same time as the other tests. Each screen is a check: the app opens on it and is still running when the picture is
/// taken. The pictures land next to the other screenshots ($SHOTS), named as in the list.
class Screens: UITest {
    /// Which share of the list this test takes (-1: none; the shared code below isn't a test of its own).
    var part: Int { -1 }
    static let parts = 8

    @MainActor func test() {
        guard part >= 0 else { return }
        // 3 minutes, not the usual 90 s: launching on Progress waits up to a minute for it to go idle (it never does)
        executionTimeAllowance = 180
        checks {
            let env = ProcessInfo.processInfo.environment
            guard let path = env["SHOTS_LIST"], let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                check(false, "the list of screens (ci/shots.txt) can be read", env["SHOTS_LIST"] ?? "(SHOTS_LIST not set)"); return
            }
            let lines = text.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            for (i, line) in lines.enumerated() where i % Screens.parts == part {
                // name | light or dark | seconds to wait | demo data | launch arguments
                let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                guard f.count == 5 else { check(false, "a line of the list reads right", line); continue }
                XCUIDevice.shared.appearance = f[1] == "light" ? .light : .dark
                let app = XCUIApplication()
                app.launchArguments = (f[3] == "yes" ? ["-demo", "YES"] : []) + words(f[4])
                app.launch()
                settle(Double(f[2]) ?? 3)
                check(app.state == .runningForeground, "\(f[0]) opens")
                // the whole screen, which doesn't wait for the app to go idle as the app's own picture does
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: env["SHOTS"] ?? NSTemporaryDirectory()).appendingPathComponent("\(f[0]).png"))
                app.terminate()
            }
        }
    }

    /// The arguments as a shell would split them: spaces apart, "quoted parts" kept whole (without their quotes).
    func words(_ s: String) -> [String] {
        var out: [String] = [], cur = "", quoted = false, any = false
        for c in s {
            if c == "\"" { quoted.toggle(); any = true }
            else if c == " " && !quoted { if any { out.append(cur) }; cur = ""; any = false }
            else { cur.append(c); any = true }
        }
        if any { out.append(cur) }
        return out
    }
}

final class Screens1: Screens { override var part: Int { 0 } }
final class Screens2: Screens { override var part: Int { 1 } }
final class Screens3: Screens { override var part: Int { 2 } }
final class Screens4: Screens { override var part: Int { 3 } }
final class Screens5: Screens { override var part: Int { 4 } }
final class Screens6: Screens { override var part: Int { 5 } }
final class Screens7: Screens { override var part: Int { 6 } }
final class Screens8: Screens { override var part: Int { 7 } }
