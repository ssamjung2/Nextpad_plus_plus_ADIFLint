#!/usr/bin/env python3
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
"""Fetch a newer ADIF release into the repository, for the tables built into ADIF Lint and their tests.

The plugin reads a newer release at run time (src/core/adif_spec_update.h); this brings it into the build, so it is
checked as fully as the versions before it (its data types, its ADX schemas, its history across versions).

    python3 -I tools/update_adif_spec.py            # look: is there a release newer than spec/ has?
    python3 -I tools/update_adif_spec.py --fetch    # download it into spec/adif-X.Y.Z/ and tests/fixtures/

What adif.org.uk publishes (read 2026-11-08): https://adif.org.uk/adiflatestrelease.txt holds the newest release as
three digits ("318"); https://adif.org.uk/NNN/resources is that release's archive (exports/json/all.json from 3.1.6, and
tests/ADIF_NNN_test_QSOs_<date>.adi and .adx); https://adif.org.uk/NNN/ADIF_NNN.htm its specification. The site asks
programs for a User-Agent of their own, and to keep copies rather than fetch repeatedly.
"""
import io
import pathlib
import re
import sys
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
AGENT = "ADIF Lint spec updater"


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": AGENT})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def newest_in_spec():
    found = []
    for d in (ROOT / "spec").glob("adif-*"):
        m = re.fullmatch(r"adif-(\d)\.(\d)\.(\d)", d.name)
        if m and (d / "all.json").exists():
            found.append(tuple(int(x) for x in m.groups()))
    return max(found) if found else (0, 0, 0)


def main():
    latest = get("https://adif.org.uk/adiflatestrelease.txt").decode("ascii", "replace").strip()
    if not re.fullmatch(r"\d{3}", latest):
        sys.exit(f"adiflatestrelease.txt isn't a release number: {latest!r}")
    version = tuple(int(c) for c in latest)
    have = newest_in_spec()
    name = ".".join(str(x) for x in version)
    if version <= have:
        print(f"ADIF {name} is the newest; spec/ has {'.'.join(str(x) for x in have)}. Nothing to do.")
        return
    print(f"ADIF {name} is out; spec/ has {'.'.join(str(x) for x in have)}.")
    if "--fetch" not in sys.argv:
        print("Run again with --fetch to download it.")
        return
    out = ROOT / "spec" / f"adif-{name}"
    out.mkdir(parents=True, exist_ok=True)
    archive = zipfile.ZipFile(io.BytesIO(get(f"https://adif.org.uk/{latest}/resources")))
    names = archive.namelist()
    export = next((n for n in names if n.endswith("exports/json/all.json")), None)
    if not export:
        sys.exit("the archive has no exports/json/all.json")
    (out / "all.json").write_bytes(archive.read(export))
    tests = [n for n in names if re.search(r"/tests/ADIF_\d{3}_test_QSOs_[\d_]+\.ad[ix]$", n)]
    for t in tests:
        (ROOT / "tests" / "fixtures" / pathlib.Path(t).name).write_bytes(archive.read(t))
    (out / f"ADIF_{latest}.htm").write_bytes(get(f"https://adif.org.uk/{latest}/ADIF_{latest}.htm"))
    print(f"Saved spec/adif-{name}/all.json, ADIF_{latest}.htm and {len(tests)} test files in tests/fixtures/.")
    print("Then, to build it in (see each tool's own notes):")
    print(f"  1. python3 -I tools/adif_history.py PAGES_DIR   (with ADIF_{latest}.htm among the pages; add \"{name}\" to its VERSIONS)")
    print(f"  2. python3 -I tools/gen_spec_tables.py spec/adif-{name}/all.json   (and point its SPEC_HTML at ADIF_{latest}.htm)")
    print(f"  3. tools/gen_adx_schemas.py with adx{latest}.xsd and adx{latest}generic.xsd from https://adif.org.uk/{latest}/")
    print("  4. CMakeLists.txt: OFFICIAL_ADI and the ADX test file to the new test files; spec/adif-*/SOURCE.md")


if __name__ == "__main__":
    main()
