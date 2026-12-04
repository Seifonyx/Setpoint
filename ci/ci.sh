#!/bin/bash
# Builds Setpoint and tests it, all on one Mac: the iPhone build (the .ipa files) runs in the background while the
# UI tests build and run on two simulators at once, then the screenshots of every screen are taken.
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
SIMS=${SIMS:-2}  # simulators at once (GitHub's Mac has 3 cores and 7 GB: three hung while booting)
BUNDLE=app.setpoint.ios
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
APP=simbuild/Build/Products/Debug-iphonesimulator/Setpoint.app

# 6. The simulators: the newest iOS 26 iPhone Pro, SIMS of them, kept by name (a keeper reuses them). (Xcode's own
# parallel testing, clones of one simulator, took 7 minutes to start them and was slower.)
step "simulators"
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
step "device $DEVTYPE, runtime $RUNTIME"
UDIDS=""
PIDS=""
for n in $(seq 1 $SIMS); do
    u=$(limit 60 xcrun simctl list devices -j | python3 -c "
import json, sys
d = json.load(sys.stdin)['devices'].get('$RUNTIME', [])
print(next((x['udid'] for x in d if x['name'] == 'setpoint-ci-$n'), ''))")
    [ -n "$u" ] || u=$(limit 120 xcrun simctl create "setpoint-ci-$n" "$DEVTYPE" "$RUNTIME")
    UDIDS="$UDIDS $u"
done
# booted only now: booting during the compile slows the compile far more than it saves
for u in $UDIDS; do
    (
        limit 120 xcrun simctl boot "$u" 2>/dev/null; limit 180 xcrun simctl bootstatus "$u" -b >/dev/null
        step "simulator $u booted"
        limit 30 xcrun simctl status_bar "$u" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
        limit 30 xcrun simctl ui "$u" appearance dark
        # one launch first: the first launch after booting can time out while the simulator settles
        limit 120 xcrun simctl install "$u" "$APP"
        limit 30 xcrun simctl launch "$u" $BUNDLE -demo YES >/dev/null 2>&1; sleep 5; limit 30 xcrun simctl terminate "$u" $BUNDLE 2>/dev/null
    ) < /dev/null &
    PIDS="$PIDS $!"
done
wait_for_sims() { for j in $PIDS; do wait "$j"; done; PIDS=""; }
wait_for_sims
step "simulators ready"

# 7. The UI tests, shared out between the simulators by how long each takes (longest first, to the least busy one),
# then the screenshots of every screen (ci/shots.txt), shared out the same way. Each test has 90 s (Xcode rounds that
# up to the next minute), and one that fails is run once more, so a simulator hiccup doesn't block a release but a
# real failure (failing twice) does.
python3 - "$SIMS" > "$RES/split.txt" <<'PY'
import sys
n = int(sys.argv[1])
tests = []
for line in open("../ci/ui-tests.txt"):
    line = line.split("#")[0].split()
    if len(line) == 2: tests.append((int(line[1]), line[0]))
load = [0] * n; groups = [[] for _ in range(n)]
for secs, name in sorted(tests, reverse=True):
    i = load.index(min(load)); load[i] += secs; groups[i].append(name)
for i, g in enumerate(groups): print(i, load[i], " ".join(g))
PY
cat "$RES/split.txt"
date > "$RES/crash-marker"
i=0
for u in $UDIDS; do
    classes=$(awk -v i=$i '$1 == i { for (k = 3; k <= NF; k++) print $k }' "$RES/split.txt")
    only=""; for c in $classes; do only="$only -only-testing:SetpointUITests/$c"; done
    (
        # its own result bundle (two runs writing to the same default one hung the second), and a moment apart
        sleep $((i * 20))
        t0=$(date +%s)
        TEST_RUNNER_SHOTS="$OUT" limit 1500 xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$u" $only \
            -resultBundlePath "$RES/tests-$i.xcresult" -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 90 \
            -maximum-test-execution-time-allowance 120 -retry-tests-on-failure -test-iterations 2 \
            -collect-test-diagnostics never > "$RES/uitest-log-$i.txt" 2>&1
        echo "simulator $i: tests took $(( $(date +%s) - t0 )) s" >> "$RES/timing.txt"
        # this simulator's share of the screenshots (every SIMS-th line)
        t0=$(date +%s); look=dark
        grep -vE '^(#|$)' ../ci/shots.txt | awk -v n=$SIMS -v i=$i '(NR - 1) % n == i' | while IFS='|' read -r name want wait demo args; do
            [ "$want" = "$look" ] || { limit 30 xcrun simctl ui "$u" appearance "$want"; look=$want; }
            d=""; [ "$demo" = yes ] && d="-demo YES"
            eval "set -- $d $args"
            limit 30 xcrun simctl launch "$u" $BUNDLE "$@" >/dev/null 2>&1
            sleep "$wait"
            limit 30 xcrun simctl io "$u" screenshot "$OUT/$name.png" >/dev/null 2>&1 || echo "$name" >> "$RES/shots-missing.txt"
            limit 30 xcrun simctl terminate "$u" $BUNDLE 2>/dev/null
        done
        echo "simulator $i: screenshots took $(( $(date +%s) - t0 )) s" >> "$RES/timing.txt"
    ) < /dev/null &
    PIDS="$PIDS $!"
    i=$((i + 1))
done
# recipe import from real recipe sites: needs the internet and some sites block scripts, so it's for reading, not a check
( cd .. && limit 120 node engine/check-recipe-import.js > "$OUT/recipe-import.txt" 2>&1 ) &
step "UI tests running"
wait_for_sims
step "UI tests and screenshots done"
cat "$RES/timing.txt" 2>/dev/null

# 8. Each test's last line; a test with no line (it hung, crashed or never ran) fails. A test in ios/UITests that
# isn't in ci/ui-tests.txt would never run, so that fails too.
for c in $(grep -vE '^(#|$)' ../ci/ui-tests.txt | awk '{print $1}'); do
    l=$(tail -1 "$RES/$c.txt" 2>/dev/null)
    case $l in *"checks: "*" -- PASS"|*"checks: "*" -- FAIL") say "$l" ;; *) say "$c checks: no result -- FAIL" ;; esac
done
for c in $(grep -hoE "final class [A-Za-z0-9_]+: UITest" UITests/*.swift | awk '{print $3}' | tr -d ':'); do
    grep -qE "^$c " ../ci/ui-tests.txt || say "$c checks: not in ci/ui-tests.txt, so it never ran -- FAIL"
done
grep -hE "error:|Test Case .* failed|TEST (EXECUTE )?(SUCCEEDED|FAILED)" "$RES"/uitest-log-*.txt | head -40

# 9. The app must not crash: the simulator's crash reports from this run (the app's own stack trace, for reading).
crashes=0
for f in $(find "$HOME/Library/Logs/DiagnosticReports" -name 'Setpoint*.ips' -newer "$RES/crash-marker" 2>/dev/null); do
    cp "$f" "$RES/crash-$(basename "$f" .ips).txt"; crashes=$((crashes + 1))
done
if [ $crashes = 0 ]; then say "crash checks: 1 of 1 right -- PASS (no crash reports)"
else say "crash checks: 0 of 1 right -- FAIL ($crashes crash reports, in results/crash-*.txt)"; fi
missing=$(cat "$RES/shots-missing.txt" 2>/dev/null | tr '\n' ' ')
echo "screenshots: $(ls "$OUT"/*.png 2>/dev/null | wc -l | tr -d ' ') taken${missing:+, missing: $missing}" | tee -a "$RES/summary.txt"

finish_device
fail_if_any
step "done"
echo; cat "$RES/summary.txt"
exit $failed
