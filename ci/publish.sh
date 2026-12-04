#!/bin/sh
# Publishes a built and tested commit to the owner's iPhone: both .ipa files on the "ios-latest" release, and the
# AltStore source (sidestore.json) committed to main as "SideStore source: build N". Run by ci/run.sh after ci/ci.sh
# passed, from the commit being released (BUILD_NO set by run.sh).
set -u
R=$GITHUB_REPOSITORY
SHA=$(git rev-parse HEAD)
N=${BUILD_NO:-$(git rev-list --count HEAD)}
TMP=${RUNNER_TEMP:-/tmp}
cd ios/out || exit 1
[ -f Setpoint.ipa ] && [ -f Setpoint-no-health.ipa ] || { echo "nothing to publish: no .ipa"; exit 1; }

# AltStore shows four screenshots: this run's, or (a run that didn't take them) the ones on the last release
mkdir -p "$TMP/store-shots"; rm -f "$TMP/store-shots"/*
for n in diary-light progress-light foods-light you-light; do
    if [ -f "$n.png" ]; then cp "$n.png" "$TMP/store-shots/"
    else gh release download ios-latest -R "$R" -p "$n.png" -D "$TMP/store-shots" >/dev/null 2>&1 || echo "no $n.png to show"; fi
done

gh release delete ios-latest -y --cleanup-tag -R "$R" >/dev/null 2>&1
gh release create ios-latest Setpoint.ipa Setpoint-no-health.ipa "$TMP/store-shots"/*.png --prerelease --target "$SHA" -R "$R" \
    --title "Setpoint for iPhone (latest build)" \
    --notes "Build $N · $SHA. On your iPhone: download Setpoint.ipa, then open it in AltStore." || { echo "could not make the release"; exit 1; }
cd ../..

# The source, committed to main from a worktree of its own (this checkout stays on the released commit). Main may have
# moved on meanwhile, so it's tried a few times.
python3 ci/sidestore.py "$N" ios/out/Setpoint.ipa > "$TMP/sidestore.json" || { echo "could not write sidestore.json"; exit 1; }
W=$TMP/main-worktree
git worktree remove --force "$W" >/dev/null 2>&1; rm -rf "$W"
git fetch -q origin main && git worktree add -q --detach "$W" origin/main || { echo "could not check out main"; exit 1; }
ok=no
for try in 1 2 3 4 5; do
    (
        cd "$W" && git fetch -q origin main && git reset -q --hard origin/main && cp "$TMP/sidestore.json" sidestore.json &&
        git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
            commit -q -m "SideStore source: build $N" sidestore.json && git push -q origin HEAD:main
    ) && { ok=yes; break; }
    sleep $((try * 3))
done
git worktree remove --force "$W" >/dev/null 2>&1
[ $ok = yes ] || { echo "could not commit sidestore.json to main"; exit 1; }
echo "published build 0.1.$N ($SHA) to ios-latest and the AltStore source"
