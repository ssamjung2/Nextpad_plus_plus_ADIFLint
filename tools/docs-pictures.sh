#!/bin/sh
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
# Takes the documentation's pictures: each a window of the plugin's as the window server shows it, its toolbar included, in the dark
# appearance, on made-up data (tools/docs_sample.py). A picture is a scene of tests/harness/Docs.mm, in a run of its own; four run at a
# time. Nothing online, no real log or settings.
#   tools/docs-pictures.sh BUILD_DIR OUT_DIR [scene ...]     every scene, or those named
# ADIFLINT_DOCS_DATA: a folder with POTA's park list, Illinois' park outlines and Illinois' map region (Detailed), as Settings
# downloads them (ADIFLint-pota-parks.csv, parks/, maps/), for the street-level scenes; only those are copied (skipped without it).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
build=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
shift 2
[ $# -gt 0 ] || set -- $(sed -n 's/^    {"\([a-z-]*\)", .*/\1/p' "$root/tests/harness/Docs.mm")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 "$root/tools/docs_sample.py" "$root/tests/fixtures/lookup" "$root/data/cty.csv" "$work/sample"
# For the picture of every satellite: their lists as the Map downloads them (CelesTrak, AMSAT, SatNOGS DB), when kept there too; the
# other scenes keep the fixtures' few.
cp -R "$work/sample" "$work/sample-all"
if [ -d "${ADIFLINT_DOCS_DATA:-}/satellites" ]; then cp "$ADIFLINT_DOCS_DATA"/satellites/* "$work/sample-all/satellites/"; fi
printf '%s\n' "$@" | xargs -P 4 -n 1 sh -c '
    sample=sample
    [ "$4" != map-satellites-all ] || sample=sample-all
    if ADIFLINT_TEST_DOCS="$4" ADIFLINT_SNAPSHOT_DIR="$1" "$2/host_harness" "$2/ADIFLint.dylib" "$3/$sample" >"$3/$4.txt" 2>&1; then echo "$4"
    else echo "$4 failed:"; grep FAIL "$3/$4.txt" || tail -3 "$3/$4.txt"; exit 1; fi' sh "$out" "$build" "$work"
# Wide enough for a page to show sharp, and half the size.
for scene; do [ ! -f "$out/$scene.png" ] || sips -Z 2000 "$out/$scene.png" >/dev/null; done
