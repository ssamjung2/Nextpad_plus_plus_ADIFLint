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
# The string extractor's comment stripper: a section's title is a comment in all but name, so an apostrophe in one must not
# start a character literal that hides the strings after it, and a character literal never runs past its line.
cat > "$dir/strip_probe.py" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from extract_strings import strip_comments
src = "#pragma mark - The tests' interface\nT(@\"kept one\");\nint c = 'x'; // it's\nT(@\"kept two\");\n"
out = strip_comments(src)
print('ok' if 'kept one' in out and 'kept two' in out and 'interface' not in out and "it's" not in out else 'lost: ' + repr(out))
PY
probe=$(python3 -I "$dir/strip_probe.py" "$root/tools")
if [ "$probe" != ok ]; then
    echo "lang_scripts: extract_strings hides strings after an apostrophe in a #pragma mark title: $probe"
    bad=1
fi
[ "$bad" = 0 ] && echo "lang_scripts: the language check fails on a harness that can't load, stops early or crashes; the string extractor reads a section's title as a comment"
exit $bad
