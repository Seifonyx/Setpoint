#!/bin/sh
# Publishes a built and tested commit to the owner's iPhone, the way an app store release works: the version from
# ios/WhatsNew.md (ci/version.sh) gets a release of its own, v<version>, with both .ipa files and its What's New as
# notes; the AltStore source (sidestore.json) lists it above the earlier versions, committed to main as
# "SideStore source: <version> (build N)". "ios-latest" keeps the newest .ipa files too, for the release page.
# Run by ci/run.sh after ci/ci.sh passed, from the commit being released (BUILD_NO set by run.sh).
set -u
R=$GITHUB_REPOSITORY
SHA=$(git rev-parse HEAD)
N=${BUILD_NO:-$(git rev-list --count HEAD)}
V=$(sh ci/version.sh)
TMP=${RUNNER_TEMP:-/tmp}
[ -f ios/out/Setpoint.ipa ] && [ -f ios/out/Setpoint-no-health.ipa ] || { echo "nothing to publish: no .ipa"; exit 1; }

# the version's own release: made the first time, its notes and files brought up to date by later builds of it
python3 - "$V" > "$TMP/notes.md" <<'PY'
import re, sys
v, on, out, summary = sys.argv[1], False, [], []
for line in open("ios/WhatsNew.md", encoding="utf-8"):
    m = re.match(r"^##\s*(\S+)", line)
    if m: on = m.group(1) == v; continue
    if not on or not line.strip(): continue
    if line.startswith("- "): out.append(line.rstrip())
    else: summary.append(line.strip())
print("## What's new in Setpoint " + v + "\n\n" + (" ".join(summary) + "\n\n" if summary else "") + ("\n".join(out) or "- Improvements and fixes."))
PY
printf '\nBuild %s · %s. On your iPhone: open AltStore or SideStore and update, or download Setpoint.ipa and open it there.\n' "$N" "$SHA" >> "$TMP/notes.md"
if gh api "repos/$R/releases/tags/v$V" >/dev/null 2>&1; then
    gh release edit "v$V" -R "$R" --notes-file "$TMP/notes.md" >/dev/null 2>&1 || echo "could not update the notes of v$V"
else
    gh release create "v$V" -R "$R" --target "$SHA" --title "Setpoint $V" --notes-file "$TMP/notes.md" >/dev/null 2>&1 ||
        { echo "could not make the release v$V"; exit 1; }
fi
gh release upload "v$V" ios/out/Setpoint.ipa ios/out/Setpoint-no-health.ipa --clobber -R "$R" >/dev/null 2>&1 ||
    { echo "could not add the .ipa files to v$V"; exit 1; }

# ios-latest: the newest .ipa files, whatever their version
gh release delete ios-latest -y --cleanup-tag -R "$R" >/dev/null 2>&1
gh release create ios-latest ios/out/Setpoint.ipa ios/out/Setpoint-no-health.ipa --prerelease --target "$SHA" -R "$R" \
    --title "Setpoint for iPhone (latest build)" \
    --notes "Setpoint $V, build $N · $SHA. On your iPhone: download Setpoint.ipa, then open it in AltStore." ||
    echo "could not update ios-latest"

# AltStore's screenshots: this run's if it took them, otherwise the source keeps the ones it shows now (the screenshots
# after the release bring them up to date)
shots=$(sh ci/store-shots.sh ios/out "$V")
sh ci/source.sh "SideStore source: $V (build $N)" release "$N" "$V" ios/out/Setpoint.ipa "$shots" || { echo "could not commit sidestore.json to main"; exit 1; }
echo "published Setpoint $V (build $N, $SHA) to v$V and the AltStore source"
