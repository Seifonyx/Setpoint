#!/bin/sh
# Writes the AltStore/SideStore source with ci/sidestore.py and commits it to main, from a worktree of its own (this
# checkout stays on the released commit). Main may move on meanwhile, so it's tried a few times, each time from main's
# latest sidestore.json.
#     sh ci/source.sh "<commit message>" release <N> <version> <ipa> [screenshot URLs]
#     sh ci/source.sh "<commit message>" shots <N> <screenshot URLs>
# Prints "source: committed", "source: unchanged" or "source: skipped" (shots for a build that's no longer the newest).
set -u
msg=$1; shift
TMP=${RUNNER_TEMP:-/tmp}
W=$TMP/source-worktree
git worktree remove --force "$W" >/dev/null 2>&1; rm -rf "$W"
git fetch -q origin main && git worktree add -q --detach "$W" origin/main || { echo "could not check out main"; exit 1; }
out=fail
for try in 1 2 3 4 5; do
    (cd "$W" && git fetch -q origin main && git reset -q --hard origin/main) || { sleep $((try * 3)); continue; }
    SOURCE_OLD="$W/sidestore.json" python3 ci/sidestore.py "$@" > "$TMP/sidestore.json"; st=$?
    if [ $st = 3 ]; then out=skipped; break; fi
    [ $st = 0 ] || { echo "could not write sidestore.json"; break; }
    if cmp -s "$TMP/sidestore.json" "$W/sidestore.json"; then out=unchanged; break; fi
    (
        cd "$W" && cp "$TMP/sidestore.json" sidestore.json &&
        git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
            commit -q -m "$msg" sidestore.json && git push -q origin HEAD:main
    ) && { out=committed; break; }
    sleep $((try * 3))
done
git worktree remove --force "$W" >/dev/null 2>&1
echo "source: $out"
[ $out != fail ]
