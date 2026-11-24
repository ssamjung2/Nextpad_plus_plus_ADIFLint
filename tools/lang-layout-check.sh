#!/bin/sh
# Fails when any language's table leaves text cut short or controls overlapping in a window, or a panel named otherwise than its
# panel table's title somewhere (tools/lang-report.sh in each language; the lang_layout test runs this).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
# The build under test: the folder given (CTest passes its own), else ADIFLINT_BUILD_DIR, else build/. Without a harness
# there the reports would be empty and every language would pass unchecked, so that fails here.
build=${1:-${ADIFLINT_BUILD_DIR:-$root/build}}
if [ ! -x "$build/host_harness" ] || [ ! -f "$build/ADIFLint.dylib" ]; then
    echo "lang-layout-check: no host_harness and ADIFLint.dylib in $build" >&2
    exit 1
fi
export ADIFLINT_BUILD_DIR="$build"
bad=0
for f in "$root"/data/lang/*.json; do
    lang=$(basename "$f" .json)
    out=$(sh "$root/tools/lang-report.sh" "$lang" | grep -E '^(CLIPPED|OVERLAP|FAIL)' || true)
    if [ -n "$out" ]; then
        echo "$lang:"
        echo "$out"
        bad=1
    fi
done
[ "$bad" = 0 ] && echo "no clipped or overlapping text in $(ls "$root"/data/lang/*.json | wc -l | tr -d ' ') languages"
exit $bad
