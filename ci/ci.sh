#!/bin/bash
# Builds Setpoint and tests it, all on one Mac: the iPhone build (the .ipa files) runs in the background while the
# UI tests (the screenshots of every screen among them) build and run on two simulator clones at once.
#     sh ci/ci.sh yes      everything: engine checks, the UI tests, the screenshots and the iPhone build
#     sh ci/ci.sh engine   engine checks and the iPhone build (only the food list changed)
#     sh ci/ci.sh no       engine checks and the iPhone build (tested already, or [quick])
# Run by ci/run.sh (from the push workflow or the keeper). Each check prints "<name> checks: X of Y right -- PASS" (or
# FAIL); those lines, and any build errors, go to ios/out/results/summary.txt. Exits 1 if anything failed.
set -u
TESTS=${1:-yes}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
OUT=$ROOT/ios/out
RES=$OUT/results
WORKERS=${WORKERS:-2}  # test simulators at once (clones Xcode makes; GitHub's Mac has 3 cores and 7 GB)
XCODEGEN_VERSION=2.49.0
BUILD_NO=${BUILD_NO:-$(git rev-list --count HEAD)}
rm -rf "$OUT"; mkdir -p "$RES"
: > "$RES/summary.txt"
failed=0

say() { echo "$*"; echo "$*" >> "$RES/summary.txt"; }
# each step also goes to results/steps.txt, so a run that hangs and is stopped still shows where
step() { echo "[ci $(date -u +%H:%M:%S)] $*" | tee -a "$RES/steps.txt"; }
# macOS has no timeout(1): perl's alarm ends a command that hangs
limit() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
# the first compiler errors of a log, so the summary says what broke
errors() { grep -E "error:|\*\* (BUILD|TEST BUILD|ARCHIVE) FAILED" "$1" | grep -v "^note:" | awk '!seen[$0]++' | head -${2:-15}; }

# 1. The engine (search and maths) and the food list, then their checks: quick, so a broken engine stops here.
step "engine"
if ! limit 90 node engine/build.js > "$RES/engine-build.txt" 2>&1; then
    say "engine checks: did not build -- FAIL"; tail -20 "$RES/engine-build.txt" | tee -a "$RES/summary.txt"; exit 1
fi
limit 90 node engine/search-check.js "$RES/search-check.txt" > "$RES/search.txt" 2>&1
cat "$RES/search.txt"; grep -E "checks: " "$RES/search.txt" | tail -1 >> "$RES/summary.txt" || say "search checks: no result -- FAIL"
limit 90 node ci/strings-check.js > "$RES/strings.txt" 2>&1
cat "$RES/strings.txt"; grep -E "checks: " "$RES/strings.txt" | tail -1 >> "$RES/summary.txt" || say "strings checks: no result -- FAIL"

# 2. Files dated by their last commit, so Xcode recompiles only what changed since the build it kept (cache or keeper).
step "dating files"
git ls-files -z ios | python3 -c '
import os, subprocess, sys
files = sys.stdin.read().split("\0")[:-1]
out = subprocess.run(["git", "log", "--name-only", "--format=%ct", "--", "ios"], capture_output=True, text=True).stdout
when, seen = 0, {}
for line in out.splitlines():
    if line.isdigit(): when = int(line)
    elif line and line not in seen: seen[line] = when
for f in files:
    if f in seen and os.path.exists(f): os.utime(f, (seen[f], seen[f]))'

# 3. The Xcode project (XcodeGen, pinned and kept in ~/.cache between runs).
step "xcode project"
XG=$HOME/.cache/xcodegen-$XCODEGEN_VERSION/xcodegen/bin/xcodegen
if [ ! -x "$XG" ]; then
    mkdir -p "$HOME/.cache/xcodegen-$XCODEGEN_VERSION"
    curl -fsSL -o "$HOME/.cache/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip" &&
        unzip -qo "$HOME/.cache/xcodegen.zip" -d "$HOME/.cache/xcodegen-$XCODEGEN_VERSION" && rm -f "$HOME/.cache/xcodegen.zip"
fi
[ -x "$XG" ] || { brew install xcodegen >/dev/null 2>&1; XG=$(command -v xcodegen); }
cd ios
# dated like its source, so it doesn't force a full rebuild
if ! "$XG" generate --quiet || ! touch -r project.yml Setpoint.xcodeproj/project.pbxproj; then
    say "project checks: XcodeGen failed -- FAIL"; exit 1
fi

# 4. The iPhone build, in the background (at low priority, so the UI tests come first): an unsigned .ipa for AltStore.
# Setpoint.ipa carries the Apple Health permission (ad-hoc signed so AltStore sees it); Setpoint-no-health.ipa is the same
# app without it (widgets included), for a free Apple ID that refuses the permission.
device_build() {
    limit 1500 nice -n 10 xcodebuild -project Setpoint.xcodeproj -scheme Setpoint -configuration Release -sdk iphoneos \
        -destination 'generic/platform=iOS' -derivedDataPath build \
        MARKETING_VERSION=0.1.$BUILD_NO CURRENT_PROJECT_VERSION=$BUILD_NO \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build > "$RES/device-build.txt" 2>&1 || return 1
    rm -rf pack && mkdir -p pack/health/Payload pack/plain/Payload
    cp -R build/Build/Products/Release-iphoneos/Setpoint.app pack/health/Payload/
    cp -R build/Build/Products/Release-iphoneos/Setpoint.app pack/plain/Payload/
    # inside out: the widgets first, then the app around them; both share the App Group the widgets read from
    codesign --force --sign - --entitlements Widgets/Widgets.entitlements pack/health/Payload/Setpoint.app/PlugIns/SetpointWidgets.appex &&
    codesign --force --sign - --entitlements Setpoint/Setpoint-health.entitlements pack/health/Payload/Setpoint.app &&
    codesign --force --sign - --entitlements Widgets/Widgets.entitlements pack/plain/Payload/Setpoint.app/PlugIns/SetpointWidgets.appex &&
    codesign --force --sign - --entitlements Setpoint/Setpoint-plain.entitlements pack/plain/Payload/Setpoint.app || return 1
    (cd pack/health && zip -qry "$OUT/Setpoint.ipa" Payload) && (cd pack/plain && zip -qry "$OUT/Setpoint-no-health.ipa" Payload) || return 1
    rm -rf pack
}
step "iPhone build (background)"
t_device=$(date +%s)
( device_build; echo $? > "$RES/device-status" ) &
DEVICE_PID=$!

finish_device() {
    step "waiting for the iPhone build"
    wait $DEVICE_PID
    if [ "$(cat "$RES/device-status" 2>/dev/null)" = 0 ] && [ -f "$OUT/Setpoint.ipa" ] && [ -f "$OUT/Setpoint-no-health.ipa" ]; then
        say "iPhone build checks: 1 of 1 right -- PASS (0.1.$BUILD_NO, $(( $(date +%s) - t_device )) s)"
    else
        say "iPhone build checks: 0 of 1 right -- FAIL (the app did not build for iPhone)"
        e=$(errors "$RES/device-build.txt"); [ -n "$e" ] || e=$(tail -5 "$RES/device-build.txt" 2>/dev/null)
        echo "$e" | tee -a "$RES/summary.txt"
        failed=1
    fi
}
fail_if_any() { grep -q -- "-- FAIL" "$RES/summary.txt" && failed=1; }

if [ "$TESTS" != yes ]; then
    finish_device; fail_if_any
    step "done"; echo; cat "$RES/summary.txt"; exit $failed
fi

# 5. The app and the UI tests for the simulator (in the foreground: the tests wait for it).
step "simulator build"
t_sim=$(date +%s)
if ! xcodebuild -project Setpoint.xcodeproj -scheme Setpoint -configuration Debug -sdk iphonesimulator \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath simbuild CODE_SIGNING_ALLOWED=NO \
        build-for-testing > "$RES/sim-build.txt" 2>&1; then
    if grep -q "UITests/" "$RES/sim-build.txt" && ! grep -E "error:" "$RES/sim-build.txt" | grep -qv "UITests/"; then
        say "UI tests checks: the tests did not build -- FAIL"
        for f in $(grep -oE "UITests/[A-Za-z]+\.swift:[0-9]+:[0-9]+: error" "$RES/sim-build.txt" | cut -d: -f1 | sort -u); do say "  did not build: $f"; done
    else
        say "simulator build checks: the app did not build for the simulator -- FAIL"
    fi
    errors "$RES/sim-build.txt" | tee -a "$RES/summary.txt"
    finish_device; step "done"; echo; cat "$RES/summary.txt"; exit 1
fi
step "simulator build done in $(( $(date +%s) - t_sim )) s"
XCTESTRUN=$(ls simbuild/Build/Products/*.xctestrun | head -1)

# 6. The simulator: the newest iOS 26 iPhone Pro, kept by name (a keeper reuses it). It stays shut down: Xcode makes
# WORKERS clones of it and hands the test classes out to them (two separate test runs at once hung).
step "simulator"
read -r DEVTYPE RUNTIME <<EOF
$(limit 60 xcrun simctl list -j | python3 -c '
import json, sys
d = json.load(sys.stdin)
rts = sorted([r for r in d["runtimes"] if r.get("isAvailable") and r["identifier"].split(".")[-1].startswith("iOS-26")],
             key=lambda r: [int(x) for x in r["version"].split(".")], reverse=True)
rt = rts[0]["identifier"]
phones = [x for x in d["devices"].get(rt, []) if x["name"].startswith("iPhone") and x.get("isAvailable", True)]
pro = [x for x in phones if "Pro" in x["name"] and "Max" not in x["name"]]
dt = (pro or phones)[0]["deviceTypeIdentifier"]
print(dt, rt)')
EOF
SIM=$(limit 60 xcrun simctl list devices -j | python3 -c "
import json, sys
d = json.load(sys.stdin)['devices'].get('$RUNTIME', [])
print(next((x['udid'] for x in d if x['name'] == 'setpoint-ci'), ''))")
[ -n "$SIM" ] || SIM=$(limit 120 xcrun simctl create setpoint-ci "$DEVTYPE" "$RUNTIME")
limit 60 xcrun simctl shutdown "$SIM" >/dev/null 2>&1
step "simulator $SIM ($DEVTYPE, $RUNTIME)"

# 7. The UI tests, the screenshots among them (ScreensTests.swift takes ci/shots.txt in eight parts), on WORKERS clones
# at once. Each test has 90 s (Xcode rounds that up to the next minute; the Screens tests ask for 3), and one that fails is run once more, so a
# simulator hiccup doesn't block a release but a real failure (failing twice) does. One that runs out of time isn't
# run again.
date > "$RES/crash-marker"
# recipe import from real recipe sites: needs the internet and some sites block scripts, so it's for reading, not a check
( cd .. && limit 120 node engine/check-recipe-import.js > "$OUT/recipe-import.txt" 2>&1 ) < /dev/null &
step "UI tests running on $WORKERS clones"
t0=$(date +%s)
TEST_RUNNER_SHOTS="$OUT" TEST_RUNNER_SHOTS_LIST="$ROOT/ci/shots.txt" limit 1500 xcodebuild test-without-building \
    -xctestrun "$XCTESTRUN" -destination "id=$SIM" \
    -parallel-testing-enabled YES -parallel-testing-worker-count "$WORKERS" \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 90 -maximum-test-execution-time-allowance 180 \
    -retry-tests-on-failure -test-iterations 2 -collect-test-diagnostics never > "$RES/uitest-log.txt" 2>&1 < /dev/null
step "UI tests done in $(( $(date +%s) - t0 )) s"
grep -E "Test Case .* (passed|failed) \(" "$RES/uitest-log.txt" | sed -E 's/.*SetpointUITests\.([A-Za-z0-9]+) test\]. /\1 /' > "$RES/timing.txt"

# 8. Each test's last line; a test with no line (it hung, crashed or never ran) fails.
for c in $(grep -hoE "^final class [A-Za-z0-9_]+:" UITests/*.swift | awk '{print $3}' | tr -d ':'); do
    l=$(tail -1 "$RES/$c.txt" 2>/dev/null)
    case $l in *"checks: "*" -- PASS"|*"checks: "*" -- FAIL") say "$l" ;; *) say "$c checks: no result (hung, crashed or never ran) -- FAIL" ;; esac
done
grep -hE "error:|exceeded execution time|TEST (EXECUTE )?(SUCCEEDED|FAILED)" "$RES/uitest-log.txt" | cut -c1-300 | head -40

# 9. The app must not crash: the simulator's crash reports from this run (the app's own stack trace, for reading).
crashes=0
for f in $(find "$HOME/Library/Logs/DiagnosticReports" -name 'Setpoint*.ips' -newer "$RES/crash-marker" 2>/dev/null); do
    cp "$f" "$RES/crash-$(basename "$f" .ips).txt"; crashes=$((crashes + 1))
done
if [ $crashes = 0 ]; then say "crash checks: 1 of 1 right -- PASS (no crash reports)"
else say "crash checks: 0 of 1 right -- FAIL ($crashes crash reports, in results/crash-*.txt)"; fi
echo "screenshots: $(ls "$OUT"/*.png 2>/dev/null | wc -l | tr -d ' ') taken" | tee -a "$RES/summary.txt"

finish_device
fail_if_any
step "done"
echo; cat "$RES/summary.txt"
exit $failed
