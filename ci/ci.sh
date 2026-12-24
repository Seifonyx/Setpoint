#!/bin/bash
# Builds Setpoint and tests it, all on one Mac: the iPhone build (the .ipa files) runs in the background while the
# UI tests build and run, one after another, on one simulator.
#     bash ci/ci.sh yes      engine checks, the UI tests and the iPhone build
#     bash ci/ci.sh engine   engine checks and the iPhone build (only the food list changed)
#     bash ci/ci.sh no       engine checks and the iPhone build (tested already, or [quick])
#     bash ci/ci.sh shots    the screenshots of every screen (ci/shots.txt) into ios/out/shots (after a release)
# Run by ci/run.sh (from the push workflow or the keeper). Each check prints "<name> checks: X of Y right -- PASS" (or
# FAIL); those lines, and any build errors, go to ios/out/results/summary.txt. Exits 1 if anything failed.
#
# One simulator, on purpose: GitHub's Mac has 3 cores and 7 GB. Two simulators testing at once made opening the app
# take about 95 s instead of a few, three hung while booting, and Xcode's own parallel testing took 7 minutes to start
# its copies (all measured 4 December 2026). One runs a test in 20 to 60 s.
set -u
MODE=${1:-yes}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
OUT=$ROOT/ios/out
if [ "$MODE" = shots ]; then RES=$OUT/shots/results; rm -rf "$OUT/shots"; else RES=$OUT/results; rm -rf "$OUT"; fi
mkdir -p "$RES"
: > "$RES/summary.txt"
BUNDLE=app.setpoint.ios
XCODEGEN_VERSION=2.49.0
BUILD_NO=${BUILD_NO:-$(git rev-list --count HEAD)}
VERSION=$(sh ci/version.sh)   # the version people see (ios/WhatsNew.md); BUILD_NO tells its builds apart
failed=0

say() { echo "$*"; echo "$*" >> "$RES/summary.txt"; }
# each step also goes to results/steps.txt, so a run that hangs and is stopped still shows where
step() { echo "[ci $(date -u +%H:%M:%S)] $*" | tee -a "$RES/steps.txt"; }
# macOS has no timeout(1): perl's alarm ends a command that hangs
limit() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
# the first compiler errors of a log, so the summary says what broke
errors() { grep -E "error:|\*\* (BUILD|TEST BUILD|ARCHIVE) FAILED" "$1" | grep -v "^note:" | awk '!seen[$0]++' | head -${2:-15}; }
# Out of time (ci/run.sh's limit): stop everything this run started, so the job ends now with its log instead of
# waiting on a test run that still holds the output open.
out_of_time() {
    say "ci checks: out of time at step \"$(tail -1 "$RES/steps.txt" 2>/dev/null)\" -- FAIL"
    pkill -f "xcodebuild" 2>/dev/null; pkill -f "xcrun simctl" 2>/dev/null; pkill -P $$ 2>/dev/null
    exit 1
}
trap out_of_time ALRM TERM

# 1. The engine (search and maths) and the food list, then their checks: quick, so a broken engine stops here.
step "engine"
if ! limit 90 node engine/build.js > "$RES/engine-build.txt" 2>&1; then
    say "engine checks: did not build -- FAIL"; tail -20 "$RES/engine-build.txt" | tee -a "$RES/summary.txt"; exit 1
fi
if [ "$MODE" != shots ]; then
    limit 90 node engine/search-check.js "$RES/search-check.txt" > "$RES/search.txt" 2>&1
    cat "$RES/search.txt"; grep -E "checks: " "$RES/search.txt" | tail -1 >> "$RES/summary.txt" || say "search checks: no result -- FAIL"
    limit 90 node engine/uses-check.js > "$RES/uses.txt" 2>&1
    cat "$RES/uses.txt"; grep -E "checks: " "$RES/uses.txt" | tail -1 >> "$RES/summary.txt" || say "uses checks: no result -- FAIL"
    limit 90 node engine/pass-check.js > "$RES/pass.txt" 2>&1
    cat "$RES/pass.txt"; grep -E "checks: " "$RES/pass.txt" | tail -1 >> "$RES/summary.txt" || say "pass checks: no result -- FAIL"
    limit 90 node engine/label-check.js > "$RES/label.txt" 2>&1
    cat "$RES/label.txt"; grep -E "checks: " "$RES/label.txt" | tail -1 >> "$RES/summary.txt" || say "label checks: no result -- FAIL"
    limit 90 node engine/plate-check.js > "$RES/plate.txt" 2>&1
    cat "$RES/plate.txt"; grep -E "checks: " "$RES/plate.txt" | tail -1 >> "$RES/summary.txt" || say "plate checks: no result -- FAIL"
    limit 90 node ci/strings-check.js > "$RES/strings.txt" 2>&1
    cat "$RES/strings.txt"; grep -E "checks: " "$RES/strings.txt" | tail -1 >> "$RES/summary.txt" || say "strings checks: no result -- FAIL"
fi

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
        MARKETING_VERSION=$VERSION CURRENT_PROJECT_VERSION=$BUILD_NO \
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
DEVICE_PID=""
start_device() {
    step "iPhone build (background)"
    t_device=$(date +%s)
    ( device_build; echo $? > "$RES/device-status"; echo "$(( $(date +%s) - t_device ))" > "$RES/device-secs" ) < /dev/null &
    DEVICE_PID=$!
}
# With the UI tests it starts once the simulator is ready: compiling while it booted made booting take 5 1/2 minutes.
# It still ends long before the tests do.
[ "$MODE" = engine ] || [ "$MODE" = no ] && start_device
finish_device() {
    [ -n "$DEVICE_PID" ] || return 0
    step "waiting for the iPhone build"
    wait $DEVICE_PID
    if [ "$(cat "$RES/device-status" 2>/dev/null)" = 0 ] && [ -f "$OUT/Setpoint.ipa" ] && [ -f "$OUT/Setpoint-no-health.ipa" ]; then
        say "iPhone build checks: 1 of 1 right -- PASS ($VERSION build $BUILD_NO, built in $(cat "$RES/device-secs") s)"
    else
        say "iPhone build checks: 0 of 1 right -- FAIL (the app did not build for iPhone)"
        e=$(errors "$RES/device-build.txt"); [ -n "$e" ] || e=$(tail -5 "$RES/device-build.txt" 2>/dev/null)
        echo "$e" | tee -a "$RES/summary.txt"
        failed=1
    fi
}
fail_if_any() { grep -q -- "-- FAIL" "$RES/summary.txt" && failed=1; }
finish() { finish_device; fail_if_any; step "done"; echo; cat "$RES/summary.txt"; exit $failed; }

[ "$MODE" = yes ] || [ "$MODE" = shots ] || finish

# 5. The app and the UI tests for the simulator (in the foreground: the tests wait for it).
step "simulator build"
t_sim=$(date +%s)
# (long commands run in the background and are waited for: bash runs the out-of-time trap only then)
xcodebuild -project Setpoint.xcodeproj -scheme Setpoint -configuration Debug -sdk iphonesimulator \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath simbuild CODE_SIGNING_ALLOWED=NO \
    build-for-testing > "$RES/sim-build.txt" 2>&1 < /dev/null &
if ! wait $!; then
    if grep -q "UITests/" "$RES/sim-build.txt" && ! grep -E "error:" "$RES/sim-build.txt" | grep -qv "UITests/"; then
        say "UI tests checks: the tests did not build -- FAIL"
        for f in $(grep -oE "UITests/[A-Za-z]+\.swift:[0-9]+:[0-9]+: error" "$RES/sim-build.txt" | cut -d: -f1 | sort -u); do say "  did not build: $f"; done
    else
        say "simulator build checks: the app did not build for the simulator -- FAIL"
    fi
    errors "$RES/sim-build.txt" | tee -a "$RES/summary.txt"
    finish
fi
step "simulator build done in $(( $(date +%s) - t_sim )) s"
XCTESTRUN=$(ls simbuild/Build/Products/*.xctestrun | head -1)
APP=simbuild/Build/Products/Debug-iphonesimulator/Setpoint.app

# 6. The simulator: the newest iOS 26 iPhone Pro that comes with the Mac (one made fresh spent 5 minutes on its first
# boot), left booted (a keeper reuses it, booted).
step "simulator"
read -r DEVTYPE RUNTIME SIM <<EOF
$(limit 60 xcrun simctl list -j | python3 -c '
import json, sys
d = json.load(sys.stdin)
rts = sorted([r for r in d["runtimes"] if r.get("isAvailable") and r["identifier"].split(".")[-1].startswith("iOS-26")],
             key=lambda r: [int(x) for x in r["version"].split(".")], reverse=True)
rt = rts[0]["identifier"]
phones = [x for x in d["devices"].get(rt, []) if x["name"].startswith("iPhone") and x.get("isAvailable", True)]
pro = [x for x in phones if "Pro" in x["name"] and "Max" not in x["name"]]
x = (pro or phones)[0]
print(x["deviceTypeIdentifier"], rt, x["udid"])')
EOF
[ -n "$SIM" ] || { say "simulator checks: no iOS 26 iPhone on this Mac -- FAIL"; finish; }
limit 180 xcrun simctl boot "$SIM" 2>/dev/null; limit 300 xcrun simctl bootstatus "$SIM" -b >/dev/null
step "simulator booted"
limit 30 xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
limit 30 xcrun simctl ui "$SIM" appearance dark
# one launch first: the first launch after booting can time out while the simulator settles
limit 180 xcrun simctl install "$SIM" "$APP"
# the keeper's simulator stays up between pushes, and once it ran the last push's tests from the runner it already had
# (a new test was missing, an old one ran in its place): take the runner off so this build's is put on
limit 30 xcrun simctl uninstall "$SIM" app.setpoint.ios.uitests.xctrunner 2>/dev/null || true
step "app installed"
limit 60 xcrun simctl launch "$SIM" $BUNDLE -demo YES >/dev/null 2>&1; sleep 5; limit 30 xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null
step "simulator $SIM ready ($DEVTYPE, $RUNTIME)"
[ "$MODE" = yes ] && [ -z "${ONLY:-}" ] && start_device

# The screenshots of every screen (after a release, from ci/run.sh): opened by launch arguments, the picture taken
# after the line's wait.
if [ "$MODE" = shots ]; then
    look=dark; n=0
    grep -vE '^(#|$)' ../ci/shots.txt | while IFS='|' read -r name want wait demo args; do
        # the keeper wants the Mac for a push: stop here (it takes them all again later)
        if [ -n "${SHOTS_STOP:-}" ] && [ -e "$SHOTS_STOP" ]; then : > "$OUT/shots/stopped"; say "screenshots stopped: a push is waiting"; break; fi
        [ "$want" = "$look" ] || { limit 30 xcrun simctl ui "$SIM" appearance "$want"; look=$want; }
        d=""; [ "$demo" = yes ] && d="-demo YES"
        eval "set -- $d $args"
        limit 60 xcrun simctl launch "$SIM" $BUNDLE "$@" >/dev/null 2>&1
        sleep "$wait"
        limit 30 xcrun simctl io "$SIM" screenshot "$OUT/shots/$name.png" >/dev/null 2>&1 || say "screenshot $name: missing"
        limit 30 xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null
    done
    limit 30 xcrun simctl ui "$SIM" appearance dark
    say "screenshots: $(ls "$OUT"/shots/*.png 2>/dev/null | wc -l | tr -d ' ') of $(grep -vcE '^(#|$)' ../ci/shots.txt) taken"
    step "done"; exit 0
fi

# 7. The UI tests, one after another. Each test has 90 s (Xcode rounds that up to 2 minutes), and one that fails is run
# once more, so a simulator hiccup doesn't block a release but a real failure (failing twice) does. One that runs out
# of time isn't run again.
date > "$RES/crash-marker"
# recipe import from real recipe sites: needs the internet and some sites block scripts, so it's for reading, not a check
( cd .. && limit 120 node engine/check-recipe-import.js > "$OUT/recipe-import.txt" 2>&1 ) < /dev/null &
# An app that hangs says nothing, so a short run ([only ...]) keeps its screen every few seconds (results/doing-*.jpg)
# and, twice, what it was doing (results/doing-*.txt; naming the functions takes a minute or two).
( n=10; k=0; while [ -n "${ONLY:-}" ] && [ $n -lt 40 ] && sleep 3; do
    p=$(pgrep -f "/Setpoint.app/Setpoint" | head -1); [ -n "$p" ] || continue
    n=$((n + 1)); limit 30 xcrun simctl io "$SIM" screenshot --type=jpeg "$RES/doing-$n.jpg" >/dev/null 2>&1
    { date -u +%H:%M:%S; ps -o pid,%cpu,rss,etime -p "$p" | tail -1; } | tr '\n' ' ' >> "$RES/doing.txt"; echo "$n" >> "$RES/doing.txt"
    if [ $k -lt 2 ] && [ $((n % 5)) = 0 ]; then k=$((k + 1)); limit 300 sample "$p" 1 -mayDie -file "$RES/doing-$n.txt" >/dev/null 2>&1 & fi
done; wait ) < /dev/null &
BUSY_PID=$!
step "UI tests running"
t0=$(date +%s)
only=""; for c in ${ONLY:-}; do only="$only -only-testing:SetpointUITests/$c"; done   # [only ...], see ci/run.sh
TEST_RUNNER_SHOTS="$OUT" limit 2700 xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$SIM" $only \
    -resultBundlePath "$RES/tests.xcresult" -parallel-testing-enabled NO \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 90 -maximum-test-execution-time-allowance 120 \
    -retry-tests-on-failure -test-iterations 2 -collect-test-diagnostics never > "$RES/uitest-log.txt" 2>&1 < /dev/null &
wait $!
step "UI tests done in $(( $(date +%s) - t0 )) s"
# how long each took, slowest first, for reading
grep -aE "Test Case .* (passed|failed) \(" "$RES/uitest-log.txt" | sed -E "s/.*SetpointUITests\.([A-Za-z0-9]+) test\]' (passed|failed) \(([0-9.]+) seconds\).*/\3 \1 \2/" |
    sort -rn > "$RES/timing.txt"
head -5 "$RES/timing.txt" | sed 's/^/  slowest: /'

# 8. Each test's last line; a test with no line (it hung, crashed or never ran) fails. Xcode doesn't run again a test
# that ran out of time, and on this Mac about one a run did, a different one each time: those get one more run of
# their own (a real hang hangs twice and fails).
CLASSES=$(grep -hoE "^final class [A-Za-z0-9_]+: UITest" UITests/*.swift | awk '{print $3}' | tr -d ':')
[ -n "${ONLY:-}" ] && CLASSES=$ONLY
again=""
for c in $CLASSES; do tail -1 "$RES/$c.txt" 2>/dev/null | grep -qE "checks: .* -- (PASS|FAIL)$" || again="$again $c"; done
n_again=$(echo $again | wc -w | tr -d ' ')
if [ "$n_again" -gt 0 ] && [ "$n_again" -le 5 ]; then
    step "running again (no result the first time):$again"
    only=""; for c in $again; do only="$only -only-testing:SetpointUITests/$c"; done
    TEST_RUNNER_SHOTS="$OUT" limit 600 xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$SIM" $only \
        -resultBundlePath "$RES/tests-again.xcresult" -parallel-testing-enabled NO \
        -test-timeouts-enabled YES -default-test-execution-time-allowance 90 -maximum-test-execution-time-allowance 120 \
        -collect-test-diagnostics never > "$RES/uitest-again-log.txt" 2>&1 < /dev/null &
    wait $!
    step "second run done"
fi
if [ -n "${ONLY:-}" ]; then for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do pgrep -x sample >/dev/null || break; sleep 8; done; fi
kill $BUSY_PID 2>/dev/null
for c in $CLASSES; do
    l=$(tail -1 "$RES/$c.txt" 2>/dev/null)
    case $l in *"checks: "*" -- PASS"|*"checks: "*" -- FAIL") say "$l" ;; *) say "$c checks: no result (hung, crashed or never ran) -- FAIL" ;; esac
done
grep -ahE "error:|exceeded execution time" "$RES"/uitest-log.txt "$RES"/uitest-again-log.txt 2>/dev/null | cut -c1-300 | head -30

# 9. The app must not crash: the simulator's crash reports from this run (the app's own stack trace, for reading).
crashes=0
for f in $(find "$HOME/Library/Logs/DiagnosticReports" -name 'Setpoint*.ips' -newer "$RES/crash-marker" 2>/dev/null); do
    cp "$f" "$RES/crash-$(basename "$f" .ips).txt"; crashes=$((crashes + 1))
done
if [ $crashes = 0 ]; then say "crash checks: 1 of 1 right -- PASS (no crash reports)"
else say "crash checks: 0 of 1 right -- FAIL ($crashes crash reports, in results/crash-*.txt)"; fi

finish
