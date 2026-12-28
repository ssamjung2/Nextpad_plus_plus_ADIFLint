#!/usr/bin/env python3
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
"""The texts ADIF Lint can show in another language, from its sources, and the state of each
language's table (data/lang/<code>.json) and of the retired strings (data/lang-retired.json).

    tools/extract_strings.py                 a summary per language
    tools/extract_strings.py --keys          every key, one per line (JSON strings)
    tools/extract_strings.py --missing fr    the keys the French table lacks, as JSON to fill in
    tools/extract_strings.py --check         exit 1 when a table is malformed: a key no source
                                             has (stale), placeholders that differ, a plural
                                             without its forms; when the tables' keys differ;
                                             or when a source uses a retired string again;
                                             or when a text breaks the ellipsis rule (below)
                                             (the lang_check test runs this)
    tools/extract_strings.py --retire        move every stale key, with its translations, from
                                             the tables to the retired strings
    tools/extract_strings.py --restore TEXT  move the retired string TEXT (its key) back into
                                             every table, where it was

A key is the English text. Found: T/TF/TP and N in the plugin (Objective-C literals), tr/trf/
trp and N_ in the core (C++ literals), the integration catalog's names, lines, help, field
names and notes (data/integrations/catalog.json), the plugin helpers' literal arguments (ADIFLabel,
ADIFCheckbox, ADIFTextField, ADIFPopup items, addButton:, initWithTitle:, setStatus: and the other
status setters, column titles, smallButton, pullDown, sectionTitle, wrapping, heading, syncHeading,
rowItem, chooseOpen's message, menuItem, setSummary:), the menu's names (setItem) and
plural(n, "word") ("{n} word|{n} words").

The ellipsis: ADIF Lint's own windows (buttons, their menus and frames, labels, sheets, statuses) write the single "…" (U+2026),
as Apple does; the commands' titles registered with Nextpad++ (setItem) keep three periods, in English and in every table, as
their shortcuts are kept under them; so do the few texts ELLIPSIS_KEPT names, which write code's own notation or mirror a
document. --check reads every literal of the plugin's and the core's sources (comments aside; the panel table, PanelTable.mm, among
them) and every table's keys and texts.

Every table has the same keys. A string no source uses any more is retired, not deleted: its
entries go, with the key each followed in its table, to data/lang-retired.json, so that it comes
back translated and in its place when a source uses it again. That file sits beside data/lang/,
not in it, because everything in data/lang/ ships in the plugin's lang/ folder (CMakeLists.txt,
tools/make-release.sh) and lang_layout runs each file there as a language. The tables and that
file are written as tools/merge_translations.py writes a table (json.dump, ensure_ascii off,
indent 1, a closing newline) but in their own order, so a move changes only the lines it moves.
"""
import bisect
import glob
import json
import os
import re
import shlex
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANG = os.path.join(ROOT, 'data/lang')
RETIRED = os.path.join(ROOT, 'data/lang-retired.json')
RETIRED_ABOUT = ('Strings no source uses any more, kept with their translations (and the key each followed in each table) so one '
                 'can come back translated. Not a language table: nothing loads or ships this file. A source using one again fails '
                 'tools/extract_strings.py --check; --restore "text" moves it back into every table; --retire moves the tables\' '
                 'stale keys here.')
OBJC = r'@"((?:[^"\\\n]|\\.)*)"'
OBJC_SEQ = r'(@"(?:[^"\\\n]|\\.)*"(?:\s*@"(?:[^"\\\n]|\\.)*")*)'
CPP = r'"((?:[^"\\\n]|\\.)*)"'
CPP_SEQ = r'((?<![@\w])"(?:[^"\\\n]|\\.)*"(?:\s*"(?:[^"\\\n]|\\.)*")*)'


def unescape(s):
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == '\\' and i + 1 < len(s):
            e = s[i + 1]
            if e in 'uU':
                n = 4 if e == 'u' else 8
                digits = s[i + 2:i + 2 + n]
                if len(digits) == n and all(d in '0123456789abcdefABCDEF' for d in digits):
                    out.append(chr(int(digits, 16)))
                    i += 2 + n
                    continue
            out.append({'n': '\n', 't': '\t', '"': '"', '\\': '\\', "'": "'", '0': '\0'}.get(e, '\\' + e))
            i += 2
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def joined(seq, objc):
    return ''.join(unescape(m) for m in re.findall(OBJC if objc else CPP, seq))


# The number a ' follows, when it is C++14's digit separator (100'000, 0xFF'FF): it ends where the ' is.
DIGITS = re.compile(r"(?<![\w.])[0-9][\w.']*$")
PRAGMA_MARK = re.compile(r'#[ \t]*pragma[ \t]+mark\b')


def strip_comments(src):
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if c == '"':
            j = i + 1
            while j < n and src[j] != '"':
                j += 2 if src[j] == '\\' else 1
            out.append(src[i:j + 1])
            i = j + 1
        elif c == "'" and DIGITS.search(src, max(0, i - 40), i):  # a digit separator (100'000), not a character
            out.append(c)
            i += 1
        elif c == "'":
            j = i + 1
            while j < n and src[j] not in "'\n":  # a character literal ends on its line, so a stray apostrophe hides no more
                j += 2 if src[j] == '\\' else 1
            out.append(src[i:j + 1])
            i = j + 1
        elif c == '#' and PRAGMA_MARK.match(src, i) and not src[src.rfind('\n', 0, i) + 1:i].strip():
            j = src.find('\n', i)  # a section's title is a comment in all but name: "The tests' interface" is no literal
            i = n if j < 0 else j
        elif src.startswith('//', i):
            j = src.find('\n', i)
            i = n if j < 0 else j
        elif src.startswith('/*', i):
            j = src.find('*/', i + 2)
            j = n if j < 0 else j + 2
            out.append('\n' * src.count('\n', i, j))  # its line breaks kept, so a place's line is the file's
            i = j
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def arguments(src, at, count):
    """The first `count` arguments of the call whose '(' is at src[at], as source text."""
    out, depth, i, start, n = [], 0, at + 1, at + 1, len(src)
    while i < n and len(out) < count:
        c = src[i]
        if c == '"':
            i += 1
            while i < n and src[i] != '"':
                i += 2 if src[i] == '\\' else 1
        elif c == "'":
            i += 1
            while i < n and src[i] != "'":
                i += 2 if src[i] == '\\' else 1
        elif c in '([{':
            depth += 1
        elif c in ')]}':
            if depth == 0:
                out.append(src[start:i])
                break
            depth -= 1
        elif c == ',' and depth == 0:
            out.append(src[start:i])
            start = i + 1
        i += 1
    return out


def literals(arg, objc):
    """The texts in one argument: each run of adjacent literals (both sides of a ?: too)."""
    return [joined(m.group(1), objc) for m in re.finditer(OBJC_SEQ if objc else CPP_SEQ, arg)]


def places(src, rel):
    """A function giving an offset in src (comments stripped, line breaks kept) as 'file:line'."""
    ends = [m.start() for m in re.finditer(r'\n', src)]
    return lambda offset: f'{rel}:{bisect.bisect_left(ends, offset) + 1}'


def keys():
    found = {}  # key -> first place: 'file:line' (the catalog's, its file)

    def add(key, where):
        if key and re.search(r'[A-Za-z]', key) and key not in found:
            found[key] = where

    for path in sorted(glob.glob(os.path.join(ROOT, 'src/plugin/**/*.mm'), recursive=True) +
                       glob.glob(os.path.join(ROOT, 'src/plugin/**/*.h'), recursive=True)):
        rel = os.path.relpath(path, ROOT)
        src = strip_comments(open(path, encoding='utf-8').read())
        at = places(src, rel)
        # T(@"..."), TF(@"..."), N(@"...") and the helpers' first literal
        for fn in [r'\bT', r'\bTF', r'\bN', r'ADIFLabel', r'ADIFCheckbox', r'ADIFTextField', r'smallButton', r'pullDown', r'sectionTitle',
                   r'wrapping', r'\bheading', r'syncHeading', r'rowItem']:
            for m in re.finditer(fn + r'\(', src):
                for a in arguments(src, m.end() - 1, 1):
                    for t in literals(a, True):
                        add(t, at(m.start()))
        for m in re.finditer(r'\bTP\(\s*' + OBJC_SEQ + r'\s*,\s*' + OBJC_SEQ, src):
            add(joined(m.group(1), True) + '|' + joined(m.group(2), True), at(m.start()))
        # ui::chooseOpen(@"message", ...) and ui::chooseOpen(window, @"message", ...): the open panel's message
        for m in re.finditer(r'\bchooseOpen\(', src):
            for a in arguments(src, m.end() - 1, 2):
                for t in literals(a, True):
                    add(t, at(m.start()))
        # smallButton(@"Title", @"tip", ...) and pullDown(@"Title", @"tip"): the second too
        for m in re.finditer(r'(?:smallButton|pullDown)\(\s*' + OBJC_SEQ + r'\s*,\s*' + OBJC_SEQ, src):
            add(joined(m.group(2), True), at(m.start()))
        for m in re.finditer(r'(?<![\w:])setStatus\(\s*' + CPP_SEQ, src):  # the Map's own status line
            add(joined(m.group(1), False), at(m.start()))
        for m in re.finditer(r'\bmenuItem\(\s*\w+\s*,\s*' + OBJC_SEQ, src):  # the Map's menus
            add(joined(m.group(1), True), at(m.start()))
        for m in re.finditer(r'setSummary:\s*' + CPP_SEQ, src):  # New QSO's summary line
            add(joined(m.group(1), False), at(m.start()))
        for sel in ['addButton:', 'initWithTitle:', 'setStatus:', 'setHeadline:', 'setStationStatus:', 'setMapDetailState:',
                    'setCountryStatus:', r'setLotwUsersOn:\s*\w+\s*status:', 'setPotaStatus:', 'setIotaStatus:', 'setAccount:', 'setCredit:']:
            for m in re.finditer(sel + r'\s*(?:\w+\s*\?\s*)?' + OBJC_SEQ, src):
                add(joined(m.group(1), True), at(m.start()))
        for m in re.finditer(r'ADIFPopup\(\s*@\[(.*?)\]\s*\)', src, re.S):
            for item in re.finditer(OBJC_SEQ, m.group(1)):
                add(joined(item.group(1), True), at(m.start()))
        # Column titles: {"ident", "Title", width} in ADIFRecordsColumn lists
        for m in re.finditer(r'\{\s*"[A-Za-z0-9_.:-]*"\s*,\s*' + CPP_SEQ + r'\s*,\s*\d+\s*\}', src):
            add(joined(m.group(1), False), at(m.start()))
        for m in re.finditer(r'setItem\(\s*kCmd\w+\s*,\s*' + CPP_SEQ, src):
            add(joined(m.group(1), False), at(m.start()))
        for m in re.finditer(r'\bplural\(\s*[^,()]+(?:\([^()]*\))?[^,()]*,\s*' + CPP_SEQ + r'\s*\)', src):
            w = joined(m.group(1), False)
            add('{n} ' + w + '|{n} ' + w + 's', at(m.start()))
        for fn in [r'\btr', r'\btrf', r'\bN_']:
            for m in re.finditer(fn + r'\(', src):
                for a in arguments(src, m.end() - 1, 1):
                    for t in literals(a, False):
                        add(t, at(m.start()))
        for m in re.finditer(r'\btrp\(\s*' + CPP_SEQ + r'\s*,\s*' + CPP_SEQ, src):
            add(joined(m.group(1), False) + '|' + joined(m.group(2), False), at(m.start()))
    # The integration catalog's text, shown in Settings (data/integrations/catalog.json): each service's name, line, help and
    # credential fields' names.
    catalog = os.path.join(ROOT, 'data/integrations/catalog.json')
    if os.path.exists(catalog):
        rel = os.path.relpath(catalog, ROOT)
        for entry in json.load(open(catalog, encoding='utf-8')).get('integrations', []):
            for key in ('name', 'purpose', 'help'):
                add(entry.get(key, ''), rel)
            for key in ('user', 'secret'):
                add(entry.get('credential', {}).get(key, ''), rel)
            for note in entry.get('uses', {}).values():
                add(note, rel)
    for path in sorted(glob.glob(os.path.join(ROOT, 'src/core/*.cpp'))):
        rel = os.path.relpath(path, ROOT)
        src = strip_comments(open(path, encoding='utf-8').read())
        at = places(src, rel)
        for fn in [r'\btr', r'\btrf', r'\bN_']:
            for m in re.finditer(fn + r'\(', src):
                for a in arguments(src, m.end() - 1, 1):
                    for t in literals(a, False):
                        add(t, at(m.start()))
        for m in re.finditer(r'\btrp\(\s*' + CPP_SEQ + r'\s*,\s*' + CPP_SEQ, src):
            add(joined(m.group(1), False) + '|' + joined(m.group(2), False), at(m.start()))
    return found


# Where three periods stay (the ellipsis rule, above): (file, text in the literal); '' matches any.
ELLIPSIS_KEPT = [
    ('src/core/adif_rules.cpp', ''),   # the rule catalogue, as docs/RULES.md has it (the conformance test compares them)
    ('src/core/adif_settings.h', ''),  # a stored record's key pattern, not shown
    ('', '<!DOCTYPE ...>'),            # XML's own notation
    ('', 'APP_...'),                   # a field name's pattern: APP_ and anything after it
]
COMMAND = re.compile(r'setItem\(\s*kCmd\w+\s*,\s*$')


def ellipsis_kept(rel, text):
    return any((not f or f == rel) and (not t or t in text) for f, t in ELLIPSIS_KEPT)


def ellipsis_problems(have):
    """Three periods where a window shows text, "…" in a command's title (its English or a table's), as the rule above says."""
    problems, commands = [], set()
    paths = (glob.glob(os.path.join(ROOT, 'src/plugin/**/*.mm'), recursive=True) +
             glob.glob(os.path.join(ROOT, 'src/plugin/**/*.h'), recursive=True) +
             glob.glob(os.path.join(ROOT, 'src/core/*.cpp')) + glob.glob(os.path.join(ROOT, 'src/core/*.h')))
    for path in sorted(paths):
        rel = os.path.relpath(path, ROOT)
        src = strip_comments(open(path, encoding='utf-8').read())
        at = places(src, rel)
        for m in re.finditer(r'(?<![\w\'])@?"((?:[^"\\\n]|\\.)*)"', src):
            text = unescape(m.group(1))
            command = rel == 'src/plugin/ADIFLint.mm' and COMMAND.search(src[src.rfind('\n', 0, m.start()) + 1:m.start()])
            if command:
                commands.add(text)
                if '\u2026' in text:
                    problems.append(f'{at(m.start())}: a command\'s title keeps three periods, as Nextpad++ has it (D17): {text!r}')
            elif '...' in text and not ellipsis_kept(rel, text):
                problems.append(f'{at(m.start())}: three periods where a window shows text: "\u2026" (U+2026): {text!r}')
    for path, strings in sorted(have.items()):
        for key, value in strings.items():
            if key not in commands and '...' in key and not ellipsis_kept('', key):
                problems.append(f'{path}: three periods in a window\'s text: "\u2026" (U+2026): {key!r}')
            for text in (value.values() if isinstance(value, dict) else [value]):
                if key in commands and '\u2026' in text:
                    problems.append(f'{path}: a command\'s title keeps three periods in every language (D17): {key!r} -> {text!r}')
                elif key not in commands and '...' in text and not ellipsis_kept('', key):
                    problems.append(f'{path}: three periods in a window\'s text: "\u2026" (U+2026): {key!r} -> {text!r}')
    return problems, sum('...' in c for c in commands)


PRINTF = re.compile(r'%(\d+\$)?[-+ #0\']*[\d*]*(?:\.[\d*]+)?(?:hh|h|ll|l|z|j|t|L|q)?([@diouxXeEfFgGcsp])')


def printf_order_ok(key, text):
    """printf fills its arguments in order: a translation keeps the key's order, or numbers
    every one (%2$@ %1$ld) to move them."""
    want = [m.group(0) for m in PRINTF.finditer(key.split('##')[0])]
    got = list(PRINTF.finditer(text))
    if got and all(m.group(1) for m in got):
        return sorted(re.sub(r'^%\d+\$', '%', m.group(0)) for m in got) == sorted(want)
    return [m.group(0) for m in got] == want


def placeholders(text):
    text = text.split('##')[0]  # a key's context isn't text
    out = re.findall(r'\{[A-Za-z0-9_]+\}', text)
    for m in re.finditer(r'%(?:\d+\$)?[-+ #0\']*[\d*]*(?:\.[\d*]+)?(?:hh|h|ll|l|z|j|t|L|q)?([@diouxXeEfFgGcsp%])', text):
        if m.group(1) != '%':
            out.append(re.sub(r'^%\d+\$', '%', m.group(0)))
    return sorted(out)


PLURAL_FORMS = {'en': ['one', 'other'], 'de': ['one', 'other'], 'fr': ['one', 'other'], 'es': ['one', 'other'],
                'ko': ['other'], 'ja': ['other']}


def check_table(path, known):
    problems = []
    try:
        table = json.load(open(path, encoding='utf-8'))
    except Exception as e:
        return [f'{path}: not JSON: {e}'], 0
    code = table.get('meta', {}).get('language', '')
    strings = table.get('strings', {})
    if not code or not isinstance(strings, dict):
        if 'retired' in table:
            return [f'{path}: the retired strings, not a language table: keep them in data/lang-retired.json (everything in data/lang/ '
                    'ships in the plugin\'s lang/ folder, and lang_layout runs each file there as a language)'], 0
        return [f'{path}: needs meta.language and strings'], 0
    # A string past the end of "strings" would have the plugin refuse the whole table and show English.
    problems += [f'{path}: {key!r} is outside "strings": move it in' for key in table if key not in ('meta', 'strings')]
    done = 0
    for key, value in strings.items():
        if key not in known:
            problems.append(f'{path}: stale (no source has it): {key!r}')
            continue
        if isinstance(value, dict):
            if '|' not in key:
                problems.append(f'{path}: plural forms for a text that is not a count: {key!r}')
                continue
            want = PLURAL_FORMS.get(code, ['one', 'other'])
            for form in want:
                if not value.get(form):
                    problems.append(f'{path}: {key!r} lacks its {form!r} form')
            one, other = key.split('|', 1)
            for form, text in value.items():
                if placeholders(text) != placeholders(other):
                    problems.append(f'{path}: placeholders differ in {key!r} ({form}): {text!r}')
                elif not printf_order_ok(other, text):
                    problems.append(f'{path}: printf placeholders out of order in {key!r} ({form}): {text!r}')
            done += 1
        elif isinstance(value, str):
            if '|' in key and key.count('{n}') == 2:
                problems.append(f'{path}: {key!r} is a count: give its forms')
                continue
            if value and placeholders(value) != placeholders(key):
                problems.append(f'{path}: placeholders differ: {key!r} -> {value!r}')
            elif value and not printf_order_ok(key, value):
                problems.append(f'{path}: printf placeholders out of order (number them all to move them): {key!r} -> {value!r}')
            if value:
                done += 1
        else:
            problems.append(f'{path}: {key!r}: not a string or forms')
    return problems, done


def table_paths():
    return sorted(glob.glob(os.path.join(LANG, '*.json')))


def code_of(path):
    return os.path.basename(path)[:-len('.json')]  # the plugin loads lang/<code>.json by its name


def names(paths):
    return ', '.join(os.path.basename(p) for p in paths)


def table_strings(paths):
    """Each language table's strings, by path (a file that isn't one is check_table's to report)."""
    out = {}
    for path in paths:
        try:
            table = json.load(open(path, encoding='utf-8'))
        except Exception:
            continue
        if isinstance(table, dict) and table.get('meta', {}).get('language') and isinstance(table.get('strings'), dict):
            out[path] = table['strings']
    return out


def differing_keys(have):
    """Each table's problems where the tables' keys differ (a key lost from one table only would show in English there):
    a key it lacks that the others have, or one it has that the others lack (whichever side has fewer tables is named)."""
    problems = {path: [] for path in have}
    for key in sorted(set().union(*have.values())) if have else []:
        holders = [p for p in have if key in have[p]]
        lackers = [p for p in have if key not in have[p]]
        if not lackers:
            continue
        if len(holders) >= len(lackers):
            for p in lackers:
                problems[p].append(f'{p}: lacks {key!r}, which {names(holders)} have: translate it here, or remove it from them')
        else:
            for p in holders:
                problems[p].append(f'{p}: has {key!r}, which {names(lackers)} lack: translate it there, or remove it here')
    return problems


def dumped(value):
    """A table or the retired strings as tools/merge_translations.py writes a table, keeping the order they have."""
    return json.dumps(value, ensure_ascii=False, indent=1) + '\n'


def write(path, value):
    with open(path + '.new', 'w', encoding='utf-8') as f:
        f.write(dumped(value))
    os.replace(path + '.new', path)


def retired_strings():
    """data/lang-retired.json's entries, {key: {"translations": {code: text}, "after": {code: key or null}}}, and its problems.
    "after" is the key the string followed in each table when it was retired (null: it was the first), for --restore."""
    if not os.path.exists(RETIRED):
        return {}, []
    try:
        data = json.load(open(RETIRED, encoding='utf-8'))
    except Exception as e:
        return {}, [f'{RETIRED}: not JSON: {e}']
    retired = data.get('retired') if isinstance(data, dict) else None
    if not isinstance(retired, dict) or not all(isinstance(e, dict) and isinstance(e.get('translations'), dict) and
                                                isinstance(e.get('after'), dict) for e in retired.values()):
        return {}, [f'{RETIRED}: needs "retired": each key with its "translations" and "after" by language']
    return retired, []


def shell(text):
    """text as one word on a shell's command line: '...', or $'...' when it holds a line break (bash and zsh read both)."""
    if not re.search(r'[\n\r\t]', text):
        return shlex.quote(text)
    return "$'" + text.replace('\\', '\\\\').replace("'", "\\'").replace('\n', '\\n').replace('\r', '\\r').replace('\t', '\\t') + "'"


def retired_problems(retired, found, have):
    """A retired string a source uses again (its translations exist: bring them back), or one the tables have too."""
    problems = []
    for key in retired:
        holders = [p for p in have if key in have[p]]
        if holders:
            problems.append(f'{RETIRED}: {key!r} is retired and in {names(holders)} too: a string is in the tables or retired, never '
                            f'both: delete its entry here (or, if no source uses it, run --retire to retire the tables\' entries)')
        elif key in found:
            problems.append(f'{found[key]}: uses {key!r}, a retired string: move its translations from data/lang-retired.json back '
                            f'into the tables with: python3 tools/extract_strings.py --restore {shell(key)}')
    return problems


def writable():
    """The tables and the retired strings, read to be moved between, or None (and why) when one isn't written as dumped()
    writes it: rewriting that one would change more lines than the move's."""
    tables = {}
    for path in table_paths():
        raw = open(path, encoding='utf-8').read()
        if path not in table_strings([path]):
            return None, f'{path}: not a language table (--check says why): nothing moved'
        table = json.loads(raw)
        if dumped(table) != raw:
            return None, f'{path}: not written as the tools write a table (json.dump, ensure_ascii off, indent 1, a closing newline): nothing moved'
        tables[path] = table
    data = {'about': RETIRED_ABOUT, 'retired': {}}
    if os.path.exists(RETIRED):
        raw = open(RETIRED, encoding='utf-8').read()
        if retired_strings()[1] or dumped(json.loads(raw)) != raw:
            return None, f'{RETIRED}: not as --retire writes it (--check says what is wrong, if anything): nothing moved'
        data = json.loads(raw)
    return (tables, data), ''


def retire(found):
    """Moves every stale key (in a table, in no source) from the tables to the retired strings, with its translations and the
    key it followed in each table. The retired strings are written first, so an entry is never lost."""
    loaded, why = writable()
    if not loaded:
        print(why)
        return 1
    tables, data = loaded
    stale = {key for table in tables.values() for key in table['strings'] if key not in found}
    if not stale:
        print('No stale key: nothing to retire.')
        return 0
    entries, left = data['retired'], {key: [] for key in stale}
    for path, table in tables.items():
        code, order = code_of(path), list(table['strings'])
        for i, key in enumerate(order):
            if key in stale:
                entry = entries.setdefault(key, {'translations': {}, 'after': {}})
                entry['translations'] = dict(sorted({**entry['translations'], code: table['strings'][key]}.items()))
                entry['after'] = dict(sorted({**entry['after'], code: order[i - 1] if i else None}.items()))
                left[key].append(path)
        table['strings'] = {k: v for k, v in table['strings'].items() if k not in stale}
    data['retired'] = dict(sorted(entries.items()))
    write(RETIRED, data)
    for path in sorted(set().union(*left.values())):
        write(path, tables[path])
    for key in sorted(stale):
        print(f'Retired {key!r} from {names(left[key])}')
    return 0


def place(order, key, code, entries):
    """Where a restored key goes in a table whose keys are `order`: after the key it followed there; when that one is
    retired too, after the key that one followed, and so on; else (no such key left) where it sorts: before the first key
    that sorts after it and follows one that sorts before it."""
    at = {k: i for i, k in enumerate(order)}
    # A key with no "after" for this language stands for itself, which `seen` holds: the walk stops there, and it goes where it sorts.
    seen, after = {key}, entries[key]['after'].get(code, key)
    while after in entries and after not in at and after not in seen:
        seen.add(after)
        after = entries[after]['after'].get(code, after)
    if after is None:
        return 0
    if after in at:
        return at[after] + 1
    return next((j for j, k in enumerate(order) if k > key and (j == 0 or order[j - 1] < key)), len(order))


def restore(key, found):
    """Moves one retired string back into every table that has its translation in the list, each where it was, and takes it
    off the list. The tables are written first, so an entry is never lost."""
    loaded, why = writable()
    if not loaded:
        print(why)
        return 1
    tables, data = loaded
    entries = data['retired']
    if key not in entries:
        print(f'{key!r} is not in {RETIRED}: nothing moved (the text is the key, exactly as --check prints it)')
        return 1
    have = [p for p, table in tables.items() if key in table['strings']]
    if have:
        print(f'{key!r} is in {names(have)} already: nothing moved')
        return 1
    entry, back = entries[key], []
    for path, table in tables.items():
        code = code_of(path)
        if code not in entry['translations']:
            print(f'{path}: the list has no translation of {key!r} for it: translate it there')
            continue
        order = list(table['strings'].items())
        order.insert(place([k for k, _ in order], key, code, entries), (key, entry['translations'][code]))
        table['strings'] = dict(order)
        write(path, table)
        back.append(path)
    del entries[key]
    write(RETIRED, data)
    print(f'Restored {key!r} to {names(back)}' + ('' if key in found else ': no source uses it yet, so --check calls it stale until one does'))
    return 0


def pseudo(text):
    """Marked and about a third longer, placeholders kept: for finding text that isn't
    translated, and layouts too tight for longer languages."""
    accents = str.maketrans('aeiouAEIOUcnyCNY', 'àéîõüÀÉÎÕÜçñýÇÑÝ')
    parts = re.split(r'(\{[A-Za-z0-9_]+\}|%(?:\d+\$)?[-+ #0\']*[\d*]*(?:\.[\d*]+)?(?:hh|h|ll|l|z|j|t|L|q)?[@diouxXeEfFgGcsp%]|\n)', text)
    body = ''.join(p if (p.startswith('{') or p.startswith('%') or p == '\n') else p.translate(accents) for p in parts)
    letters = len(re.sub(r'[^A-Za-z]', '', text))
    return '⟦' + body + '·' * max(1, letters // 3) + '⟧'


def main():
    found = keys()
    args = sys.argv[1:]
    if '--pseudo' in args:
        out = args[args.index('--pseudo') + 1]
        strings = {}
        for k in found:
            if '|' in k and k.count('{n}') == 2:
                one, other = k.split('|', 1)
                strings[k] = {'one': pseudo(one), 'other': pseudo(other)}
            else:
                strings[k] = pseudo(k)
        json.dump({'meta': {'language': 'qps', 'name': 'Pseudo', 'note': 'test only'}, 'strings': strings}, open(out, 'w', encoding='utf-8'),
                  ensure_ascii=False, indent=0)
        print(f'{len(strings)} pseudo texts in {out}')
        return 0
    if '--keys' in args:
        for k in sorted(found):
            print(json.dumps(k, ensure_ascii=False))
        return 0
    if '--missing' in args:
        code = args[args.index('--missing') + 1]
        path = os.path.join(ROOT, 'data/lang', code + '.json')
        have = json.load(open(path, encoding='utf-8')).get('strings', {}) if os.path.exists(path) else {}
        miss = {k: ({'one': '', 'other': ''} if '|' in k and k.count('{n}') == 2 else '') for k in sorted(found) if k not in have}
        print(json.dumps(miss, ensure_ascii=False, indent=1))
        return 0
    if '--retire' in args:
        return retire(found)
    if '--restore' in args:
        at = args.index('--restore') + 1
        if at == len(args):
            print('--restore needs the retired text (its key), as --check prints it')
            return 2
        return restore(args[at], found)
    bad = []
    paths = table_paths()
    have = table_strings(paths)
    differ = differing_keys(have)
    for path in paths:
        problems, done = check_table(path, found)
        problems += differ.get(path, [])
        bad += problems
        print(f'{os.path.basename(path)}: {done} of {len(found)} translated ({100 * done // max(1, len(found))}%), {len(problems)} problems')
    if not paths:
        print(f'{len(found)} texts; no tables yet')
    retired, problems = retired_strings()
    problems += retired_problems(retired, found, have)
    bad += problems
    print(f'{os.path.basename(RETIRED)}: {len(retired)} retired strings, {len(problems)} problems')
    problems, commands = ellipsis_problems(have)
    bad += problems
    print(f'ellipsis: "\u2026" in the windows\' texts, three periods in the {commands} commands\' titles that have them (D17), {len(problems)} problems')
    for p in bad[:60]:
        print(p)
    if any(': stale (no source has it): ' in p for p in bad):
        print('A stale key is one no source uses any more: python3 tools/extract_strings.py --retire moves each, with its '
              'translations, to data/lang-retired.json.')
    return 1 if ('--check' in args and bad) else 0


if __name__ == '__main__':
    sys.exit(main())
