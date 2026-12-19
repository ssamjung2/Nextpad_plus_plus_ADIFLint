#!/bin/sh
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
# The language layout check (tools/lang-layout-check.sh, through tools/lang-report.sh) against stand-in harnesses: it passes only
# when every language's report reached its end (its REPORT DONE line) with the harness's status 0, so a harness that can't load
# the plugin, stops part-way or crashes fails it rather than reporting nothing to complain of.
#   lang_scripts.sh WORK_DIR
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
dir="$1"
rm -rf "$dir" && mkdir -p "$dir"
bad=0
# One case: a stand-in host_harness whose body is `$2`, and whether the check must pass (0) or fail (1).
case_() {
    name=$1 body=$2 want=$3
    build="$dir/$name"
    mkdir -p "$build"
    : > "$build/ADIFLint.dylib"
    printf '#!/bin/sh\n%s\n' "$body" > "$build/host_harness"
    chmod +x "$build/host_harness"
    sh "$root/tools/lang-layout-check.sh" "$build" > "$build/out.txt" 2>&1
    got=$?
    [ "$got" -ne 0 ] && got=1
    if [ "$got" != "$want" ]; then
        echo "lang_scripts: $name: lang-layout-check exited $got, wanted $want:"
        sed 's/^/    /' "$build/out.txt"
        bad=1
    fi
}
case_ whole 'echo "UNTRANSLATED [x] y"; echo "REPORT DONE"' 0
case_ clipped 'echo "CLIPPED [x] y"; echo "REPORT DONE"' 1
case_ unloaded 'echo "dlopen: no such file" >&2; exit 1' 1
case_ stopped 'echo "UNTRANSLATED [x] y"' 1
case_ crashed 'echo "UNTRANSLATED [x] y"; kill -SEGV $$' 1
case_ failed_after_done 'echo "REPORT DONE"; exit 1' 1
[ "$bad" = 0 ] && echo "lang_scripts: the language check fails on a harness that can't load, stops early or crashes"
exit $bad
