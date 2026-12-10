#!/bin/sh
# AltStore's four screenshots, from a folder of screenshots, onto the version's release (v<version>) under names made
# from their content: a new picture gets a new address, so AltStore shows it instead of the one it saved before, and
# an unchanged one keeps its address. Prints their addresses, comma separated (nothing if there were none).
#     URLS=$(sh ci/store-shots.sh <folder> <version>)
set -u
dir=$1; V=$2
R=$GITHUB_REPOSITORY
TMP=${RUNNER_TEMP:-/tmp}
out=$TMP/store-shots-named; rm -rf "$out"; mkdir -p "$out"
urls=""
for n in diary-light progress-light foods-light you-light; do
    f=$dir/$n.png; [ -f "$f" ] || continue
    h=$(shasum -a 256 "$f" | cut -c1-10)
    cp "$f" "$out/$n-$h.png"
    urls="$urls${urls:+,}https://github.com/$R/releases/download/v$V/$n-$h.png"
done
[ -n "$urls" ] || exit 0
gh release upload "v$V" "$out"/*.png --clobber -R "$R" >/dev/null 2>&1 || { echo "could not add AltStore's screenshots" >&2; exit 0; }
echo "$urls"
