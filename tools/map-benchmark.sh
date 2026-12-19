#!/bin/sh
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
# The Interactive Map's benchmark: its frames timed during a drag, a trackpad pan and its momentum, a pinch, a wheel zoom, a held
# key, the globe turned and hover, on generated logs of 10,000, 30,000 and 100,000 QSOs, in each projection, zoom, palette and set of
# layers, a frame and a layer at a time, and each gesture's end (its sharp frame, and when the list's refill lands) (the host harness's
# ADIFLINT_TEST_MAP_BENCHMARK mode; tests/harness/MapBenchmark.mm). It measures; it checks nothing, so it is not in the CTest suite.
# The logs are the same bytes on every run (a fixed seed; their SHA-256 in the results).
#
#   tools/map-benchmark.sh OUT                       one run: OUT.md, OUT.tsv, and the logs in OUT-logs/
#   tools/map-benchmark.sh --summary OUT RUN...      the runs' medians (and their spread) as OUT.md and OUT.tsv
#
# What to run: ADIFLINT_BENCH_LOGS (sizes, "10000,30000,100000"), ADIFLINT_BENCH_SETS ("matrix,layers,night,gestures"; also "hover",
# "ends", each gesture's end on every projection for its pictures, "terrain", the terrain at rest on every projection at 1x and 4x,
# alone and with the heavy layers, by day and by Night, for its pictures, "frames", the frames that aren't a gesture's: a key pressed
# once, hover, the spots' tick, a setting; "pinch", a large pinch in and out, flat and on the globe; "globe", the globe turned and
# zoomed at 0.25, 1x and 4x; "zooms", a drag and a pinch at each of a list of zooms, the globe's and the flat map's; "sharp", the
# globe dragged at each zoom, by day and by Night, its last step's frame (turned) against its end's sharp one, the marks hidden: the
# share of pixels past 8, 32 and 64 levels, a map of where for the worst (OUT-sharp-*.png), both kept with ADIFLINT_BENCH_PICTURES;
# "texture", the globe's turn's pictures made at once, their tiles' times; "reach", held arrow keys at the key repeat's interval and
# a drag half way round on the globe at 0.25, 0.5 and 1x, its steps turned and drawn; "making", the globe chosen from a flat map and
# its turn's pictures made, with the main thread's longest hold), ADIFLINT_BENCH_GAP (the run loop between steps, seconds),
# ADIFLINT_BENCH_FOOTPRINT=1 (the memory by store after each scenario), ADIFLINT_BENCH_CONTACT=1 (New QSO open with a contact in it, as
# for the set "typing": a key a step typed in it),
# ADIFLINT_BENCH_ONLY (scenarios whose names contain one of these, comma-separated), ADIFLINT_BENCH_STEPS (60). Run it with
# nothing else busy: the load average is recorded for each scenario.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
if [ "${1:-}" = --summary ]; then
    shift
    exec python3 -I "$root/tools/map_benchmark_summary.py" "$@"
fi
out=${1:?usage: map-benchmark.sh OUT}
case "$out" in /*) ;; *) out="$(pwd)/$out" ;; esac
# The build under test: ADIFLINT_BUILD_DIR, else build/.
build=${ADIFLINT_BUILD_DIR:-$root/build}
if [ ! -x "$build/host_harness" ] || [ ! -f "$build/ADIFLint.dylib" ]; then
    echo "map-benchmark: no host_harness and ADIFLint.dylib in $build (build them first)" >&2
    exit 2
fi
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
# A copy of the lookup fixtures: the spots written for the run go there, never into the repository.
cp -R "$root/tests/fixtures/lookup" "$dir/lookup"
echo "map-benchmark: load average $(sysctl -n vm.loadavg)"
# The display woken (caffeinate -u: it doesn't come on for -d alone) and kept awake while it runs (-d): with the screen asleep the
# frames took up to 37 times as long, which measures the sleep, not the Map.
ADIFLINT_TEST_MAP_BENCHMARK=1 ADIFLINT_BENCH_OUT="$out" caffeinate -u -d -i "$build/host_harness" "$build/ADIFLint.dylib" "$dir/lookup"
