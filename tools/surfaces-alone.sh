#!/bin/sh
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs each surface of the whole host_harness run alone (ADIFLINT_TEST_SURFACES), one harness after another, and fails when any
# fails: a surface that passes only after others have run depends on what they left. A release step (CONTRIBUTING.md, "Releasing").
#   tools/surfaces-alone.sh [BUILD_DIR] [Surface ...]     the build: the folder given, else ADIFLINT_BUILD_DIR, else build/
# Each surface's output goes to BUILD_DIR/surfaces-alone/<Surface>.txt; a line per surface says its count and how long it took.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
build=${1:-${ADIFLINT_BUILD_DIR:-$root/build}}
[ $# -gt 0 ] && shift
if [ ! -x "$build/host_harness" ] || [ ! -f "$build/ADIFLint.dylib" ]; then
    echo "surfaces-alone: no host_harness and ADIFLint.dylib in $build" >&2
    exit 1
fi
if [ $# -eq 0 ]; then  # the whole run's surfaces, as host_harness --list names them under "full:"
    set -- $("$build/host_harness" --list | awk '/^full:/ { on = 1; next } /^[^ ]/ { on = 0 } on { print $1 }')
fi
out="$build/surfaces-alone"
mkdir -p "$out"
bad=0
began=$(date +%s)
for s in "$@"; do
    start=$(date +%s)
    status=0
    ADIFLINT_TEST_SURFACES="$s" "$build/host_harness" "$build/ADIFLint.dylib" "$root/tests/fixtures/lookup" >"$out/$s.txt" 2>&1 || status=$?
    count=$(grep -E 'host checks passed' "$out/$s.txt" | tail -1 || true)
    printf '%-20s %5ss  %s\n' "$s" "$(($(date +%s) - start))" "${count:-no count (status $status)}"
    if [ "$status" != 0 ] || [ -z "$count" ]; then
        grep -E '^FAIL' "$out/$s.txt" | head -10 | sed 's/^/    /' || true
        bad=1
    fi
done
echo "$# surfaces in $(($(date +%s) - began)) s; their output in $out"
exit $bad
