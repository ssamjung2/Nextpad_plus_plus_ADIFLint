#!/usr/bin/env python3
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the parts of the comments standard (CONTRIBUTING.md, "Comments and documentation") that a tool can see.

    python3 -I tools/check_comments.py      # fails, naming each file and line, on a file that breaks the standard

The source files are those in src/, tests/ and tools/, and CMakeLists.txt; third_party/ keeps its own, tests/fixtures/ holds data.
Each one starts with the copyright line and the licence's SPDX line, after a shebang where there is one, then a block of comments
(or a Python docstring) that says what the file is: ten lines at most in src/ and tests/, longer in tools/, whose block is also the
tool's usage. No section is marked with a banner of box-drawing rules: #pragma mark, // MARK: or # MARK: marks it, which Xcode
reads. No comment names a step of the work that built the code (the h-steps, the J and K steps, the bases, the spike or the
Review): that history belongs to git and the changelog.
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FOLDERS = ('src', 'tests', 'tools')
SKIP = ('tests/fixtures',)
C_LIKE = ('.mm', '.m', '.h', '.hpp', '.cpp', '.c', '.in')
HASH = ('.py', '.sh', '.cmake')
COPYRIGHT = 'Copyright (C) 2026 Andrew Blessing'
SPDX = 'SPDX-License-Identifier: GPL-3.0-or-later'
TOP_BLOCK_MOST = 10

BANNER = re.compile('^\\s*(//|#)\\s*\u2500\u2500')
# The work's own names, written so that this file's comments don't match them.
HISTORY = [
    (re.compile(r'\bh\d{1,2}(m\d[a-z]?|[a-z])\b'), 'a step of the work'),
    (re.compile(r'\b[JK]\d{1,2}[a-z]\b'), 'a step of the work'),
    (re.compile(r'\bbase(?!64\b)\d{2,3}\b'), 'a base of the work'),
    (re.compile(r'\bspike\b', re.IGNORECASE), 'the spike'),
    (re.compile(r'\bthe Review\b'), 'the Review'),
]


def source_files():
    paths = [os.path.join(ROOT, 'CMakeLists.txt')]
    for folder in FOLDERS:
        for here, dirs, files in os.walk(os.path.join(ROOT, folder)):
            rel = os.path.relpath(here, ROOT)
            dirs[:] = sorted(d for d in dirs if not os.path.join(rel, d).startswith(SKIP))
            paths += [os.path.join(here, f) for f in sorted(files) if f.endswith(C_LIKE + HASH) or f == 'CMakeLists.txt']
    return paths


def comment_of(line, hashed):
    """The comment on a line, "" none. A C-like file's // or /* comment (a /* block's later lines start with *); a hashed file's
    # comment. A comment marker inside a string literal counts too: the shader sources are comments to a reader."""
    if hashed:
        m = re.search(r'(?:^|\s)#(?!!)(.*)$', line)
        return m.group(1) if m else ''
    m = re.search(r'//(.*)$', line) or re.search(r'/\*(.*)$', line) or re.match(r'\s*\*(?!/)(.*)$', line)
    return m.group(1) if m else ''


def top_block(lines, hashed, python):
    """How many lines the block after the licence lines has, and the line it starts on (1-based); 0 lines: none."""
    i = 1 if lines and lines[0].startswith('#!') else 0
    while i < len(lines) and (COPYRIGHT in lines[i] or SPDX in lines[i]):
        i += 1
    while i < len(lines) and not lines[i].strip():
        i += 1
    if i >= len(lines):
        return 0, i + 1
    start = i
    if python and lines[i].startswith(('"""', "'''")):
        quote = lines[i][:3]
        if lines[i].count(quote) >= 2 and len(lines[i].strip()) > 3:
            return 1, start + 1
        i += 1
        while i < len(lines) and quote not in lines[i]:
            i += 1
        return i - start + 1, start + 1
    marker = '#' if hashed else '//'
    while i < len(lines) and lines[i].lstrip().startswith(marker) and not lines[i].startswith('#!'):
        i += 1
    return i - start, start + 1


def check(path):
    rel = os.path.relpath(path, ROOT)
    hashed = path.endswith(HASH) or os.path.basename(path) == 'CMakeLists.txt'
    with open(path, encoding='utf-8') as f:
        lines = f.read().split('\n')
    faults = []
    first = 1 if lines and lines[0].startswith('#!') else 0
    if len(lines) < first + 2 or COPYRIGHT not in lines[first] or SPDX not in lines[first + 1]:
        faults.append(f'{rel}:{first + 1}: the copyright line, then the SPDX line, don\'t start the file')
    count, at = top_block(lines, hashed, path.endswith('.py'))
    if count == 0:
        faults.append(f'{rel}:{at}: no block after the licence lines saying what the file is')
    elif count > TOP_BLOCK_MOST and not rel.startswith('tools' + os.sep):
        faults.append(f'{rel}:{at}: the top block has {count} lines (ten at most; the rest goes beside the code it describes)')
    for n, line in enumerate(lines, 1):
        if BANNER.match(line):
            faults.append(f'{rel}:{n}: a banner marks a section (#pragma mark, // MARK: or # MARK: does)')
        said = comment_of(line, hashed)
        for pattern, what in HISTORY:
            m = pattern.search(said)
            if m:
                faults.append(f'{rel}:{n}: the comment names {what} ("{m.group(0)}"): history belongs to git and the changelog')
    return faults


def main():
    files = source_files()
    faults = [fault for path in files for fault in check(path)]
    for fault in faults:
        print(fault)
    print(f'{len(files)} files, {len(faults)} problems')
    return 1 if faults else 0


if __name__ == '__main__':
    sys.exit(main())
