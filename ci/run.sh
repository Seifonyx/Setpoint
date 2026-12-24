#!/bin/sh
# One push, start to end: decides what to test, runs ci/ci.sh, publishes a release, and puts the result on the commit
# as a check run (its summary the "-- PASS/FAIL" lines, its text the end of the log).
#     sh ci/run.sh tests     a test/<name> branch: build and test. Check run "tests".
#     sh ci/run.sh release   main: build, test unless tested already or [quick], publish to AltStore. Check run
#                            "release" (and "tests" when it tested).
#     sh ci/run.sh shots     the screenshots of every screen for this commit (after a release), no check run.
# Run by the push workflow's Mac job (.github/workflows/ios.yml) or by the keeper (ci/keeper.sh), from the checked-out
# commit. Needs GH_TOKEN with checks and contents write.
set -u
KIND=$1
R=$GITHUB_REPOSITORY
SHA=$(git rev-parse HEAD)
URL="${GITHUB_SERVER_URL:-https://github.com}/$R/actions/runs/$GITHUB_RUN_ID"
TMP=${RUNNER_TEMP:-/tmp}
LOG=$TMP/run-$SHA.log
RES=ios/out/results
export BUILD_NO=$(git rev-list --count HEAD)
VERSION=$(sh ci/version.sh)
branch=${BRANCH:-${GITHUB_REF_NAME:-$KIND}}

# The screenshots of every screen, onto ios-preview and, for AltStore's page, the four it shows onto the version's
# release, with the source pointing at them (sidestore.json on main: "SideStore source: screenshots of build N"). For
# reading: a failure here fails nothing. Exits 3 when stopped for a waiting push (the keeper takes them again later).
shots() {
    { perl -e 'alarm shift; exec @ARGV or exit 127' 1500 bash ci/ci.sh shots 2>&1
      pkill -f "xcrun simctl" 2>/dev/null; } | perl -MPOSIX -pe '$| = 1; print strftime("%H:%M:%S ", gmtime)'
    S=ios/out/shots
    if [ -e $S/stopped ]; then echo "screenshots stopped for a waiting push"; return 3; fi
    if ls $S/*.png >/dev/null 2>&1; then
        gh api "repos/$R/releases/tags/ios-preview" >/dev/null 2>&1 ||
            gh release create ios-preview --prerelease --target "$SHA" -R "$R" --title "Setpoint for iPhone (preview, not released)"                 --notes "Screenshots of Setpoint $VERSION, build $BUILD_NO ($SHA)." >/dev/null 2>&1
        gh release upload ios-preview $S/*.png --clobber -R "$R" >/dev/null 2>&1 || echo "could not add the screenshots to ios-preview"
        urls=$(sh ci/store-shots.sh $S "$VERSION")
        [ -n "$urls" ] && { sh ci/source.sh "SideStore source: screenshots of build $BUILD_NO" shots "$BUILD_NO" "$urls" || echo "could not update AltStore's screenshots"; }
        echo "screenshots of $VERSION build $BUILD_NO added to ios-preview and AltStore"
    fi
    return 0
}
if [ "$KIND" = shots ]; then shots; exit $?; fi

new_check() { # name -> id; each check run carries the run that made it (external_id), so one left open can be closed
    gh api -X POST "repos/$R/check-runs" -f name="$1" -f head_sha="$SHA" -f status=in_progress -f details_url="$URL" \
        -f external_id="$GITHUB_RUN_ID" --jq .id
}
finish_check() { # id conclusion title summary-file text-file
    gh api -X PATCH "repos/$R/check-runs/$1" -f status=completed -f conclusion="$2" -f "output[title]=$3" \
        -F "output[summary]=@$4" -F "output[text]=@$5" >/dev/null
}

# What to test: everything, unless this commit (or one with the same content) passed already, or [quick] asks to
# release first, or only the food list changed (the engine checks cover it).
TESTS=yes
why="not tested before"
if [ "$KIND" = release ]; then
    case $(git log -1 --format=%B) in *"[quick]"*) TESTS=no; why="[quick]: released first, tested on its test branch" ;; esac
    if [ $TESTS = yes ] && t=$(sh ci/tested.sh "$SHA"); then TESTS=no; why="tested already ($t)"; fi
    base=$(gh api "repos/$R/releases/tags/ios-latest" --jq .body 2>/dev/null | grep -oE '[0-9a-f]{40}' | head -1)
else
    git fetch -q origin main 2>/dev/null
    base=$(git merge-base HEAD origin/main 2>/dev/null)
fi
if [ $TESTS = yes ] && [ -n "$base" ] && git cat-file -e "$base" 2>/dev/null && [ "$base" != "$SHA" ]; then
    changed=$(git diff --name-only "$base" "$SHA" | grep -vE '\.md$|^sidestore\.json$')
    if [ -n "$changed" ] && ! printf '%s\n' "$changed" | grep -qvE '^(foods\.json|tools/foods/)'; then
        TESTS=engine; why="only the food list changed since $base"
    fi
fi
# [only LabelInApp LabelPhotos] on a test branch: just those UI tests and no iPhone build, for trying a fix in minutes.
# It never counts as tested (the check run ends "neutral"), so a release still needs a full run.
ONLY=""
if [ "$KIND" = tests ] && [ $TESTS = yes ]; then
    ONLY=$(git log -1 --format=%B | sed -n 's/.*\[only \([A-Za-z0-9_ ]*\)\].*/\1/p' | head -1)
    [ -n "$ONLY" ] && why="only $ONLY"
fi
export ONLY
echo "$KIND at $SHA: tests $TESTS ($why)"

cid=$(new_check "$KIND") || { echo "could not make the check run"; cid=""; }
echo "$cid" > "$TMP/current-check"
t0=$(date +%s)
# each line with the time it came (UTC), so a slow part shows in the check run's text
# 52 minutes at most, so a hang still ends with its check run and log (the job itself has 60); anything it left
# running is stopped, or it would hold the log open
{
    perl -e 'alarm shift; exec @ARGV or exit 127' 3120 bash ci/ci.sh $TESTS 2>&1; echo $? > "$TMP/ci-status"
    pkill -f xcodebuild 2>/dev/null; pkill -f "xcrun simctl" 2>/dev/null
} | perl -MPOSIX -pe '$| = 1; print strftime("%H:%M:%S ", gmtime)' | tee "$LOG"
st=$(cat "$TMP/ci-status" 2>/dev/null || echo 1)

# a run that tested and passed leaves "tests" too, so the commit isn't tested again
if [ "$st" = 0 ] && [ $TESTS = yes ] && [ "$KIND" = release ]; then tests_ok=yes; else tests_ok=no; fi
if [ "$st" = 0 ] && [ "$KIND" = release ]; then
    sh ci/publish.sh 2>&1 | tee -a "$LOG"
    grep -q "^published Setpoint" "$LOG" || st=1
fi
# what this run saw, for reading (latest only): screenshots and results on the ios-preview release
if [ $TESTS = yes ]; then
    (cd ios/out && zip -qr "$TMP/results.zip" results recipe-import.txt 2>/dev/null)
    cp "$LOG" ios/out/results/log.txt
    gh release delete ios-preview -y --cleanup-tag -R "$R" >/dev/null 2>&1
    gh release create ios-preview $(ls ios/out/*.png 2>/dev/null) "$TMP/results.zip" --prerelease --target "$SHA" -R "$R" \
        --title "Setpoint for iPhone (preview, not released)" \
        --notes "Screenshots and checks of $branch at $SHA ($VERSION build $BUILD_NO), run $URL." >/dev/null 2>&1 ||
        echo "could not update ios-preview"
    rm -f "$TMP/results.zip"
fi

secs=$(( $(date +%s) - t0 ))
conclusion=success; [ -n "$ONLY" ] && conclusion=neutral; [ "$st" = 0 ] || conclusion=failure
{
    echo "$branch at $SHA: $conclusion in $secs s, tests $TESTS ($why), run $URL"
    echo
    cat "$RES/summary.txt" 2>/dev/null
    grep -E "^published Setpoint|could not" "$LOG" | sed 's/^[0-9:]* //'
} | head -c 60000 > "$TMP/summary.txt"
tail -c 60000 "$LOG" > "$TMP/text.txt"
if [ "$KIND" = release ]; then title="release $VERSION ($BUILD_NO): $conclusion in $secs s"; else title="tests: $conclusion in $secs s"; fi
[ -n "$cid" ] && { finish_check "$cid" $conclusion "$title" "$TMP/summary.txt" "$TMP/text.txt" || echo "could not finish check run $cid"; }
if [ $tests_ok = yes ]; then
    t=$(new_check tests) && finish_check "$t" success "tests: success (in the release run)" "$TMP/summary.txt" "$TMP/text.txt"
fi
: > "$TMP/current-check"
echo; cat "$TMP/summary.txt"

# After a release (and its check run, so the phone doesn't wait for this): the screenshots. Under the keeper they wait
# until no push is waiting (it runs `sh ci/run.sh shots` itself); on the push workflow's own Mac they're taken now.
if [ "$st" = 0 ] && [ "$KIND" = release ]; then
    if [ -n "${KEEPER_SHOTS:-}" ]; then echo "$SHA" > "$KEEPER_SHOTS"; echo "screenshots: taken by the keeper when no push is waiting"
    else shots; fi
fi
exit "$st"
