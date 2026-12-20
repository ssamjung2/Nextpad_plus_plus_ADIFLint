#!/bin/sh
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
# Opens every ADIF Lint window in a language and lists the texts its table didn't change,
# any overlaps, and text cut short (CLIPPED: a label, button or popup narrower than its text; SHORTENED: a window's title
# AppKit shortens in its toolbar's bar, said but not a failure). With no language, uses a pseudo-language that marks every
# text it knows and makes it a third longer, so whatever isn't marked is text the tables can't reach yet. A FAIL line is a check the run makes in the
# language: every place that names a panel says the panel table's title, as the Panels menu does. The harness's last line, REPORT DONE,
# says the run reached its end; this script exits with the harness's status, so a harness that couldn't load or crashed is seen.
#
#   tools/lang-report.sh          (pseudo-language)
#   tools/lang-report.sh de       (data/lang/de.json)
#   tools/lang-report.sh en       (no table: English)
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
lang=${1:-qps}
# The build under test: ADIFLINT_BUILD_DIR (lang-layout-check.sh sets it to CTest's build folder), else build/.
build=${ADIFLINT_BUILD_DIR:-$root/build}
if [ ! -x "$build/host_harness" ] || [ ! -f "$build/ADIFLint.dylib" ]; then
    echo "lang-report: no host_harness and ADIFLint.dylib in $build (build them first)" >&2
    exit 2
fi
if [ "$lang" = qps ]; then
    python3 -I "$root/tools/extract_strings.py" --pseudo "$dir/qps.json" > /dev/null
    export ADIFLINT_TEST_LANG_MARKER='⟦'
elif [ "$lang" != en ]; then
    cp "$root/data/lang/$lang.json" "$dir/"
fi
# A copy of the lookup fixtures: the windows it opens may ask for spots, and the fake network notes
# each request in its folder (uploads.log), which must not land in the repository.
cp -R "$root/tests/fixtures/lookup" "$dir/lookup"
status=0
ADIFLINT_TEST_LANG_REPORT=1 ADIFLINT_TEST_HOST_LANGUAGE="$lang" ADIFLINT_LANG_DIR="$dir" \
    "$build/host_harness" "$build/ADIFLint.dylib" "$dir/lookup" > "$dir/report.txt" || status=$?
grep -E '^(UNTRANSLATED|OVERLAP|CLIPPED|SHORTENED|FAIL|REPORT DONE)' "$dir/report.txt" || true
[ "$status" = 0 ] || echo "lang-report: host_harness exited with status $status" >&2
exit "$status"
