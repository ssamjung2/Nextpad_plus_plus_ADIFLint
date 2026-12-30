#!/usr/bin/env python3
# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks that the plugin's files import only the layers below them (docs/design/WINDOWING_ARCHITECTURE.md, section 10.3), that
the log's text is written in one place only (section 10.5, "Write to the log"), and that every setting is read and written
through its declaration in the settings registry (section 10.5, "Read or write a setting").

    python3 -I tools/check_layers.py            # fails on an import that goes up a layer or across content, a write, or a key
    python3 -I tools/check_layers.py --list     # prints every such import, as exception lines

The layers of src/plugin, lowest first: Foundation, Services, UI, Windowing, then the content (each folder of Panels/,
Settings/, Tools/ and Editor/ a unit of its own), then the shell (the files at the top of src/plugin). A file may import
its own unit and any lower layer. Content units don't import each other: they reach another panel through panels::, a
command, a notification or a model in Services.

tools/layer_exceptions.txt lists the imports that break this today, one "importer -> imported" a line, each group
under a comment naming the change that removes it. An import that breaks the rule and isn't listed fails the check; so does a listed one
that no longer exists, so the list only shrinks.

Writing to the log: a document's text changes only in editor::applyEdits (Editor/Lint.mm), which writes nothing unless the
document is still the version its edits were worked out from (adifhost::current); adifhost::apply reaches it.
Its unchecked write, writeEdits, is the only code that sends a Scintilla message that writes text (WRITES), and only
applyEdits calls it. The check fails, naming the file and line, on such a message anywhere else, on a call of writeEdits
outside applyEdits, on a Nextpad++ message that changes a buffer's text (NPP_WRITES), and on a message sent past
adifhost::app and sci (nppData._sendMessage outside Foundation/PluginHost.mm, or the SendMessage macro). It has no
exceptions list.

Settings: every key of ADIFLint.ini is declared once in the settings registry (src/core/adif_settings.h), and read and written
only through its declaration. The check fails, naming the file and line, on a string literal anywhere in src/plugin or src/core
(outside the registry) that is a declared key or a family's or record's prefix, when it has a capital letter (all but the eight
one-word keys, such as colour, accounts and sync., which are ordinary words that name other things too: view identifiers, page
keys, JSON members); on a call that passes any literal to the registry's by-name access (textNamed, setTextNamed), to the
retired adifhost::setting, setSetting and removeSettings, or to a codec's getter named setting; on a key
(or a family's prefix and suffix) declared twice; on a declaration nothing reads (only written, or not used at all) unless it
is kept only for its stored value or dropped (State::stored, State::dropped); on all() not listing every declaration once, in
the order declared; and on a page or panel no Settings page or panel id names. What follows from the declarations stays there: it
fails on a hand list of settings, a braced list (or an @[...] array) whose items are two or more declarations and nothing else, so a
Reset's keys, a workflow's, a style's or a Quick View's come from the declarations' groups (adif_settings.h, Groups) and a migration's
from their owner and state (removeMoved); a table of rows, each a declaration with its label or control, is not a list, and a
codec's getter names the declarations it may read and write (readerOf, writerOf), and an observer those it follows
(settings::observe). And a setting's change is told by the registry
alone (ADIFSettingChangedNotification, Foundation/SettingChanged.mm): it fails on a notification posted in src/plugin that isn't one
NOTIFICATIONS names, each announcing data or a state rather than a setting, and on a retired settings notification's name anywhere
(its constant, or its name as a string, which an observer could still name and never be called).
It has no exceptions list either.

The vocabulary (section 10.1, "One vocabulary", and 10.2's type names): a concept has the name the interface gives it. The check
fails, naming the file, the line and the name that replaced it, on a retired name in code (comments and strings aside) in src/ or
tests/, on a retired view identifier (a string literal that is one, or the part one was made from) or a retired name asked by key or
selector (a string literal, RETIRED_KEYS) in src/ or tests/, on a view identifier not in lower case (VIEW_IDENT, a string literal in
src/plugin or tests/harness, its capitals not data: DATA_IDENT), on a retired file, and on a name private to one file (PRIVATE) in
code anywhere else. The names a stored key, a stored id or another program's data spell the same way are kept, each in STORED with why.

Asking a server (section 10.5, one way to do each common thing): every HTTP request goes through Foundation/Network.mm's sessions
(ADIFSession), which send the one User-Agent, ADIFUserAgent; the project's address is ADIFProjectURL alone. The check fails, naming the
file and line, on a session or connection made anywhere else in src/ (NETWORK_MAKERS, in code), and on a "User-Agent" header or the
project's address in a string literal outside Network.mm. It has no exceptions list.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PLUGIN = ROOT / 'src' / 'plugin'
EXCEPTIONS = ROOT / 'tools' / 'layer_exceptions.txt'
SCINTILLA = ROOT / 'third_party' / 'scintilla' / 'include' / 'Scintilla.h'
NEXTPAD = ROOT / 'third_party' / 'nextpad' / 'NppPluginInterfaceMac.h'
LAYERS = {'Foundation': 1, 'Services': 2, 'UI': 3, 'Windowing': 4}
CONTENT, SHELL = 5, 6

# Scintilla's messages that change a document's text (Scintilla's documentation: text retrieval and modification, undo and
# redo, cut, copy and paste, the target, autocompletion, line indentation, and the keyboard commands that edit), and
# Nextpad++'s that replace or convert a buffer's text. Each must be defined in the bundled header, so a misspelt one can't
# weaken the check.
WRITES = ['SCI_SETTEXT', 'SCI_REPLACESEL', 'SCI_ADDTEXT', 'SCI_ADDSTYLEDTEXT', 'SCI_APPENDTEXT', 'SCI_INSERTTEXT',
          'SCI_CHANGEINSERTION', 'SCI_CLEARALL', 'SCI_DELETERANGE', 'SCI_REPLACETARGET', 'SCI_REPLACETARGETMINIMAL',
          'SCI_REPLACETARGETRE', 'SCI_UNDO', 'SCI_REDO', 'SCI_CUT', 'SCI_CUTALLOWLINE', 'SCI_PASTE', 'SCI_CLEAR',
          'SCI_REPLACERECTANGULAR', 'SCI_DELETEBACK', 'SCI_DELETEBACKNOTLINE', 'SCI_DELWORDLEFT', 'SCI_DELWORDRIGHT',
          'SCI_DELWORDRIGHTEND', 'SCI_DELLINELEFT', 'SCI_DELLINERIGHT', 'SCI_LINEDELETE', 'SCI_LINECUT',
          'SCI_LINEDUPLICATE', 'SCI_LINETRANSPOSE', 'SCI_LINEREVERSE', 'SCI_SELECTIONDUPLICATE', 'SCI_LOWERCASE',
          'SCI_UPPERCASE', 'SCI_NEWLINE', 'SCI_FORMFEED', 'SCI_TAB', 'SCI_BACKTAB', 'SCI_LINEINDENT', 'SCI_LINEDEDENT',
          'SCI_MOVESELECTEDLINESUP', 'SCI_MOVESELECTEDLINESDOWN', 'SCI_LINESJOIN', 'SCI_LINESSPLIT', 'SCI_CONVERTEOLS',
          'SCI_SETDOCPOINTER', 'SCI_AUTOCCOMPLETE', 'SCI_SETLINEINDENTATION']
NPP_WRITES = ['NPPM_RELOADFILE', 'NPPM_RELOADBUFFERID', 'NPPM_SETBUFFERFORMAT', 'NPPM_SETBUFFERENCODING', 'NPPM_ENCODESCI',
              'NPPM_DECODESCI', 'NPPM_MENUCOMMAND']
ONE_WAY = 'Editor/Lint.mm'


def unit(rel):
    """A file's layer and unit: ('Panels/Map', 5) for Panels/Map/Search.mm; ('', 6) for the shell."""
    parts = rel.split('/')
    if len(parts) == 1:
        return '', SHELL
    if parts[0] in LAYERS:
        return parts[0], LAYERS[parts[0]]
    if parts[0] == 'Panels' and len(parts) > 2:
        return f'Panels/{parts[1]}', CONTENT
    return parts[0], CONTENT


def violations():
    headers = {p.relative_to(PLUGIN).as_posix() for p in PLUGIN.rglob('*.h')}
    byname = {h.rsplit('/', 1)[-1]: h for h in headers}
    pat = re.compile(r'^\s*#\s*(?:import|include)\s+"([^"]+)"', re.M)
    out = set()
    for p in sorted(list(PLUGIN.rglob('*.h')) + list(PLUGIN.rglob('*.mm'))):
        rel = p.relative_to(PLUGIN).as_posix()
        u, layer = unit(rel)
        for name in pat.findall(p.read_text(encoding='utf-8')):
            target = name if name in headers else byname.get(name.rsplit('/', 1)[-1])
            if not target:
                continue  # the core's, the host's or a system header
            tu, tlayer = unit(target)
            if tlayer > layer or (tlayer == layer and tu != u):
                out.add(f'{rel} -> {target}')
    return out


def code_only(src):
    """src with its comments, string and character literals blanked (line breaks and offsets kept), so names in them don't count."""
    out, i, n = list(src), 0, len(src)
    while i < n:
        two = src[i:i + 2]
        if two == '//':
            while i < n and src[i] != '\n':
                out[i] = ' '
                i += 1
        elif two == '/*':
            end = src.find('*/', i + 2)
            end = n if end < 0 else end + 2
            for k in range(i, end):
                if src[k] != '\n':
                    out[k] = ' '
            i = end
        elif src[i] in '"\'':
            quote, k = src[i], i + 1
            while k < n and src[k] != quote and src[k] != '\n':
                k += 2 if src[k] == '\\' else 1
            for j in range(i + 1, min(k, n)):
                out[j] = ' '
            i = k + 1
        else:
            i += 1
    return ''.join(out)


def body(code, signature):
    """The definition whose text begins with `signature` (a regex): (where it begins, its opening brace, the end of its body), or
    None."""
    for m in re.finditer(signature, code):
        k = m.end()
        while k < len(code) and code[k] not in '{;':
            k += 1
        if k >= len(code) or code[k] == ';':
            continue  # a declaration
        depth, j = 0, k
        while j < len(code):
            depth += {'{': 1, '}': -1}.get(code[j], 0)
            j += 1
            if depth == 0:
                return m.start(), k, j
    return None


def writes():
    """Every write to a document's text outside the one way, as 'file:line: what' lines."""
    defined = SCINTILLA.read_text(encoding='utf-8') + NEXTPAD.read_text(encoding='utf-8')
    out = [f'{name} is not in the bundled headers: correct the list in tools/check_layers.py'
           for name in WRITES + NPP_WRITES if not re.search(r'#\s*define\s+' + name + r'\b', defined)]
    message = re.compile(r'\b(' + '|'.join(WRITES + NPP_WRITES) + r')\b')
    for p in sorted(list(PLUGIN.rglob('*.h')) + list(PLUGIN.rglob('*.mm'))):
        rel = p.relative_to(PLUGIN).as_posix()
        code = code_only(p.read_text(encoding='utf-8'))
        line = lambda offset: code.count('\n', 0, offset) + 1
        write = checked = None
        if rel == ONE_WAY:
            write = body(code, r'static\s+void\s+writeEdits\s*\(')
            checked = body(code, r'\bbool\s+applyEdits\s*\(')
            if not write or not checked:
                out.append(f'src/plugin/{rel}: writeEdits or applyEdits not found: the one way to write to the log is to be here')
        within = lambda span, offset: span is not None and span[1] <= offset < span[2]
        for m in message.finditer(code):
            if not within(write, m.start()):
                out.append(f'src/plugin/{rel}:{line(m.start())}: {m.group(1)} changes a document\'s text outside the one way '
                           f'(writeEdits, in editor::applyEdits, {ONE_WAY})')
        for m in re.finditer(r'\bwriteEdits\s*\(', code):
            at_definition = write is not None and write[0] <= m.start() < write[1]
            if not at_definition and not within(checked, m.start()):
                out.append(f'src/plugin/{rel}:{line(m.start())}: writeEdits, the unchecked write, called outside '
                           f'editor::applyEdits ({ONE_WAY}), which checks the version first')
        for m in re.finditer(r'\b_sendMessage\b|\bSendMessage[AW]?\s*\(', code):
            if rel != 'Foundation/PluginHost.mm' or not m.group(0).startswith('_sendMessage'):
                out.append(f'src/plugin/{rel}:{line(m.start())}: a message sent past adifhost::app and sci, '
                           f'where no write can be seen')
    return out


REGISTRY_H = ROOT / 'src' / 'core' / 'adif_settings.h'
REGISTRY_CPP = ROOT / 'src' / 'core' / 'adif_settings.cpp'
PAGES = PLUGIN / 'Settings' / 'PageTable.mm'
LAYOUT_H = ROOT / 'src' / 'core' / 'adif_layout.h'
DECLARATION = re.compile(r'^inline constexpr (Flag|Number|Decimal|Text|Record|Retired|Family<\w+>) (\w+)\{', re.M)
WRITES_ONLY = re.compile(r'\.\s*(set|setText|clear|setItems|setRounded)\s*\(')


def literals(src):
    """Each string literal outside comments (C and Objective-C): (its offset, its text)."""
    out, i, n = [], 0, len(src)
    while i < n:
        two = src[i:i + 2]
        if two == '//':
            i = src.find('\n', i)
            i = n if i < 0 else i
        elif two == '/*':
            end = src.find('*/', i + 2)
            i = n if end < 0 else end + 2
        elif src[i] == "'":
            k = i + 1
            while k < n and src[k] != "'" and src[k] != '\n':
                k += 2 if src[k] == '\\' else 1
            i = k + 1
        elif src[i] == '"':
            k, text = i + 1, []
            while k < n and src[k] != '"' and src[k] != '\n':
                text.append(src[k:k + 2] if src[k] == '\\' else src[k])
                k += 2 if src[k] == '\\' else 1
            out.append((i, ''.join(text)))
            i = k + 1
        else:
            i += 1
    return out


def registry():
    """The registry's declarations, in order: (name, kind, key, suffix, state, line); its page and panel constants."""
    text = REGISTRY_H.read_text(encoding='utf-8')
    decls = []
    for m in DECLARATION.finditer(text):
        end = text.find('};', m.end())
        body = text[m.end():end]
        strings = [s for _, s in literals(body)]
        kind = 'Family' if m.group(1).startswith('Family') else m.group(1)
        key = strings[0] if strings else ''
        suffix = strings[-2] if kind == 'Family' and len(strings) >= 2 else ''
        state = re.search(r'State::(\w+)', body)
        decls.append((m.group(2), kind, key, suffix, state.group(1) if state else 'live', text.count('\n', 0, m.start()) + 1))
    names = lambda ns: dict(re.findall(r'\*?(\w+) = "([^"]*)"', re.search(r'namespace ' + ns + r' \{(.*?)\}  // namespace', text, re.S).group(1)))
    return decls, names('page'), names('panel')


# The notifications the plugin may post: each announces data or a state, not a setting's change (that is the registry's,
# ADIFSettingChangedNotification, posted only by Foundation/SettingChanged.mm). A new one is added here with what it announces.
NOTIFICATIONS = {
    'ADIFAccountsChangedNotification': 'the accounts (ADIFLint-integrations.json, not the ini)',
    'ADIFApplicationsChangedNotification': "the applications and each one's status, one a turn",
    'ADIFAwardSitesChangedNotification': "what the sites with awards say of yours",
    'ADIFChosenQsoChangedNotification': 'the logged QSOs chosen in the Log Table, shown in QSO Details and the Static Map',
    'ADIFCurrentQsoChangedNotification': 'the QSO New QSO is making',
    'ADIFDatabaseChangedNotification': 'the local database',
    'ADIFDocumentChangedNotification': 'the active log, checked again',
    'ADIFIotaGroupsChangedNotification': 'the IOTA groups downloaded',
    'ADIFLanguageChangedNotification': "the language in use (its table loaded; Nextpad++'s own moves it too)",
    'ADIFMapDetailChangedNotification': 'the map detail downloaded',
    'ADIFMapLookShownNotification': "the Map showed its look again (its layers and home, which Map Display's page follows)",
    'ADIFHuntChangedNotification': "the hunt's ticks and Needed (its settings, told as one), its band and mode group (not kept)",
    'ADIFHuntShownNotification': 'the stations the Spots panel and the Map show from the hunt',
    'ADIFOpportunitiesChangedNotification': "Chasing's opportunities ranked afresh",
    'ADIFPanelClosedNotification': 'a panel closed (its own window, or its frame in the console), told by its host',
    'ADIFPanelShownNotification': 'a panel shown or hidden',
    'ADIFParkOutlinesChangedNotification': 'park outlines downloaded or removed',
    'ADIFPotaParksChangedNotification': 'the POTA parks downloaded',
    'ADIFQsoLoggedNotification': 'a QSO logged',
    'ADIFRadioChangedNotification': "the radio's state and status",
    'ADIFShortcutsRestoredNotification': 'the kept shortcuts put on the menus again',
    'ADIFSolarChangedNotification': 'space weather',
    'ADIFSatellitesChangedNotification': 'the satellites',
    'ADIFSatelliteInHandChangedNotification': 'the satellite in hand on the Map',
    'ADIFSpecUpdateChangedNotification': "the ADIF version check's state and its result",
    'ADIFSpotsChangedNotification': 'the spots',
    'ADIFSyncChangedNotification': "the pipelines and their activity",
    'ADIFViewChangedNotification': 'the one window in another of its views',
    'NSControlTextDidChangeNotification': "AppKit's, posted for a field filled in code",
}
# Retired: each told one setting's change, which is the registry's notification's to tell.
RETIRED_NOTIFICATIONS = ['ADIFOfflineChangedNotification', 'ADIFSlowNetworkChangedNotification', 'ADIFNightModeChangedNotification',
                         'ADIFMapDisplayChangedNotification', 'ADIFOperatingStyleChangedNotification', 'ADIFStationProfileChangedNotification',
                         'ADIFShortcutsChangedNotification']
REGISTRY_POST = PLUGIN / 'Foundation' / 'SettingChanged.mm'


def braced_lists(code):
    """Each braced list and @[...] array in code: (its offset, its top-level items as text)."""
    out, pairs = [], {'{': '}', '[': ']', '(': ')'}
    for i, c in enumerate(code):
        if c != '{' and not (c == '[' and i and code[i - 1] == '@'):
            continue
        depth, j, items, start = 0, i, [], i + 1
        while j < len(code):
            ch = code[j]
            if ch in pairs:
                depth += 1
            elif ch in pairs.values():
                depth -= 1
                if depth == 0:
                    items.append(code[start:j])
                    break
            elif ch in ',;' and depth == 1:
                if ch == ';':
                    items = None  # a block of statements, not a list
                    break
                items.append(code[start:j])
                start = j + 1
            j += 1
        if items:
            out.append((i, [s.strip() for s in items if s.strip()]))
    return out


def settings_check():
    """Every key read or written outside its declaration, declared twice or read by nothing, as 'file:line: what' lines."""
    out = []
    decls, pages, panels = registry()
    rel_h = REGISTRY_H.relative_to(ROOT).as_posix()
    # Declared once: a key, or a family's prefix with its suffix.
    seen = {}
    for name, kind, key, suffix, state, line in decls:
        if (key, suffix) in seen:
            out.append(f'{rel_h}:{line}: {key}{"…" + suffix if suffix else ""} is declared twice (first as {seen[(key, suffix)]})')
        seen.setdefault((key, suffix), name)
    keys = {key for _, kind, key, _, _, _ in decls if any(c.isupper() for c in key)}  # one-word keys are ordinary words too
    # all(): every declaration once, in order.
    cpp = REGISTRY_CPP.read_text(encoding='utf-8')
    listing = cpp[cpp.find('const std::vector<const Spec *> &all()'):cpp.find('const std::vector<const Spec *> &writtenFirst()')]
    listed = re.findall(r'&(\w+)\.(?:of\.)?spec\b', listing)
    if listed != [d[0] for d in decls]:
        missing = [d[0] for d in decls if d[0] not in listed]
        extra = [n for n in listed if n not in [d[0] for d in decls]]
        out.append(f'{REGISTRY_CPP.relative_to(ROOT).as_posix()}: all() is to list every declaration once, in the order declared'
                   + (f' (missing: {", ".join(missing)})' if missing else '') + (f' (not declared: {", ".join(extra)})' if extra else '')
                   + ('' if missing or extra else ' (out of order)'))
    # Pages and panels named.
    page_keys = set(re.findall(r'^\s*\{@"([^"]+)", N\(', PAGES.read_text(encoding='utf-8'), re.M))
    panel_ids = set(re.findall(r'inline constexpr const char \*\w+ = "([^"]+)"', LAYOUT_H.read_text(encoding='utf-8')))
    for p in pages.values():
        if p and p not in page_keys:
            out.append(f'{rel_h}: page "{p}" is no Settings page (Settings/PageTable.mm)')
    for p in panels.values():
        if p and not p[0].isupper() and p not in panel_ids:  # a window's name, or the menu, is capitalised
            out.append(f'{rel_h}: panel "{p}" is no panel id (adif_layout.h)')
    # Reads and writes outside the registry.
    files = sorted(list(PLUGIN.rglob('*.h')) + list(PLUGIN.rglob('*.mm')) + list((ROOT / 'src' / 'core').glob('*.h')) +
                   list((ROOT / 'src' / 'core').glob('*.cpp')))
    reads = {name: 0 for name, *_ in decls}
    use = re.compile(r'\bsettings::(\w+)\b')
    by_name = re.compile(r'\b(textNamed|setTextNamed|setting|setSetting|removeSettings)\s*\(\s*@?"')
    for p in files:
        if p in (REGISTRY_H, REGISTRY_CPP):
            continue
        rel = p.relative_to(ROOT).as_posix()
        src = p.read_text(encoding='utf-8')
        line = lambda offset: src.count('\n', 0, offset) + 1
        for offset, s in literals(src):
            if s in keys:
                out.append(f'{rel}:{line(offset)}: "{s}" is a settings key: read and write it through its declaration (adif_settings.h)')
        code = code_only(src)
        for m in by_name.finditer(code):
            out.append(f'{rel}:{line(m.start())}: {m.group(1)} with a key string: read and write it through its declaration (adif_settings.h)')
        for m in use.finditer(code):
            if m.group(1) in reads and not WRITES_ONLY.match(code, m.end()):
                reads[m.group(1)] += 1
    # Hand lists of settings, and notifications.
    names_re = '|'.join(sorted({d[0] for d in decls}, key=len, reverse=True))
    declared = re.compile(r'^&?\s*(?:adif::)?settings::(?:' + names_re +
                          r')\b(?:\s*\.\s*(?:of\s*\.\s*)?spec\b(?:\s*\(\s*\))?|\s*\.\s*key\s*\(\s*\))?$')
    access = re.compile(r'\b(?:readerOf|writerOf|observe|observeOnMain|changed)\s*\(\s*$')  # a codec's keys; an observer's
    post = re.compile(r'postNotificationName:\s*([^\s\]]+)')
    for p in files:
        if p in (REGISTRY_H, REGISTRY_CPP):
            continue
        rel = p.relative_to(ROOT).as_posix()
        src = p.read_text(encoding='utf-8')
        code = code_only(src)
        line = lambda offset: src.count('\n', 0, offset) + 1
        for offset, items in braced_lists(code):
            if len(items) >= 2 and all(declared.match(s) for s in items) and not access.search(code[max(0, offset - 40):offset]):
                out.append(f'{rel}:{line(offset)}: a hand list of {len(items)} settings: let the declarations say it (a group, adif_settings.h)')
        for name in RETIRED_NOTIFICATIONS:
            for m in re.finditer(r'\b' + name + r'\b', code):
                out.append(f'{rel}:{line(m.start())}: {name} is retired: a setting\'s change is ADIFSettingChangedNotification\'s')
            # its name as a string ("ADIFOfflineChanged"), which no compiler checks: an observer of it is never called
            for m in re.finditer(r'@"(' + name[:-len('Notification')] + r'(?:Notification)?)"', src):
                out.append(f'{rel}:{line(m.start())}: "{m.group(1)}" is {name}\'s name, retired: a setting\'s change is '
                           'ADIFSettingChangedNotification\'s')
        if p.suffix == '.mm' and p.is_relative_to(PLUGIN):
            for m in post.finditer(code):
                what = m.group(1)
                if what == 'ADIFSettingChangedNotification' and p == REGISTRY_POST:
                    continue
                if what not in NOTIFICATIONS:
                    out.append(
                        f'{rel}:{line(m.start())}: {what} posted: a setting\'s change is told by the registry (ADIFSettingChangedNotification); '
                        f'data or a state is named in tools/check_layers.py\'s NOTIFICATIONS')
    for name, kind, key, suffix, state, line in decls:
        if not reads[name] and state not in ('stored', 'dropped'):
            out.append(f'{rel_h}:{line}: {name} ({key}) is declared but nothing reads it: read it, remove it, or mark it State::stored')
    return out


# The names section 10.1 retired, each with what replaced it. A name that is still right elsewhere is retired in one folder only
# (a tuple): `_style` was the Map view's look; `docked`, a panel the console holds, which it says as adopted or in the console.
RETIRED = {
    'ADIFWorkspace': 'ADIFConsole', 'ADIFWorkspaceWindow': 'ADIFConsoleWindow', 'workspace': 'console',
    'ADIFDockFrame': 'ADIFConsoleFrame', 'ADIFDockHeader': 'ADIFConsoleHeader', 'ADIFDockBody': 'ADIFConsoleBody',
    'ADIFDockClip': 'ADIFConsoleClip', 'mapkit': 'mapview', 'worldmap': 'map', 'ADIFMapWindow': 'windowing::makeHost',
    'ADIFContactMapView': 'ADIFStaticMapView', 'gContactMapWindow': 'gStaticMapHost.window',
    'openContactMap': 'openStaticMap', 'closeContactMap': 'closeStaticMap', 'toggleContactMap': 'toggleStaticMap',
    'contactMapShown': 'staticMapShown', 'kContactMap': 'kStaticMap',
    'gQsoInfoWindow': 'gQsoDetailsHost.window', 'openQsoInfo': 'openQsoDetailsWindow', 'ADIFAccordion': 'ADIFCard',
    'ADIFAccordionHeader': 'ADIFCardHeader', 'ADIFNewQsoPanel': 'ADIFQsoPanel', 'ADIFToolWindow': 'ADIFTaskWindow, ADIFRecordsTable',
    'ADIFDockPanel': 'windowing::makeHost', 'ADIFDockWindow': 'windowing::makeHost', 'ADIF_DOCKABLE_WINDOW': 'ADIF_WINDOW_HOST',
    'ADIFDockable': 'ADIFWindowHost', 'dockItem': 'panelId', 'ADIFSettingsPanel': 'ADIFSettingsWindow',
    'ADIFQsoFieldsPanel': 'ADIFQsoFieldsWindow', 'ADIFButtonRow': 'ADIFWrapRow', 'ADIFFlowView': 'ADIFWrapRow',
    'StyleChoice': 'DisplayChoice', 'spotterStyleFallback': 'spottersFallback',
    'ADIFMapStyle': 'ADIFMapLook', 'savedStyle': 'savedLook', 'applyStyle': 'applyLook', 'fillStyle': 'fillLook',
    'styleButton': 'displayButton', 'stylew': 'displayw', 'kMapStyle': 'kMapAppearance', 'rehost': 'retint',
    'ADIFEnrichPanel': 'ADIFEnrichLogWindow', 'ADIFAidsPage': 'ADIFAidsDocument',
    ('_style', 'src/plugin/Panels/Map/'): '_look', ('docked', 'src/plugin/'): 'adopted, inConsole',
    # A panel is named by its id (adif_layout.h), never by a number: the console, the panel table, the window host and the harness.
    'ADIFDockItem': 'the panel\'s id (adif_layout.h, panels::Spec\'s id)', 'panelItem': 'panelId', 'itemOf': 'panels::find(id)',
    'panelOf': 'the panel\'s id (panels::Spec\'s id)', 'itemName': 'the panel\'s title (panels::find(id)->title)',
    'gStaticMapWindow': 'gStaticMapHost.window', 'gQsoDetailsWindow': 'gQsoDetailsHost.window',
    # Settings' pages merged and renamed (the Settings plan's section 3): a page's class is its page's.
    'ADIFProfilesPage': 'ADIFStationPage', 'ADIFPreferencesPage': 'ADIFGeneralPage', 'ADIFQsoDataPage': 'ADIFReferenceDataPage',
    'ADIFPotaPage': 'ADIFReferenceDataPage', 'ADIFMapPage': 'ADIFReferenceDataPage',
    # The panel table's toolbar flag: the console's toolbar shows the panels too, not only the Map's.
    'mapToolbar': 'toolbar (panels::Spec\'s flag)',
    # A panel's closing is told one way, by its host, however it closes.
    'ADIFPanelClosedInConsoleNotification': 'ADIFPanelClosedNotification',
    # The theme's tokens by one name each (10.5).
    'kADIFMargin': 'theme::kMargin', 'kADIFSpacing': 'theme::kSpacing', 'ADIFSeverityColor': 'theme::severity',
    # Features by the names they have now: Sync Activity (once Monitor), Uploads & Confirmations (once QSL Sync), a records table's
    # column (once the tool window's). Uploads & Confirmations' own names, in the tools only (qsl is the core's word for its own).
    'kCmdMonitor': 'kCmdSyncActivity', 'cmdMonitor': 'cmdSyncActivity', 'ADIFToolColumn': 'ADIFRecordsColumn',
    'cmdQslSync': 'cmdUploadsAndConfirmations', 'QslSync': 'Overview (Tools/Uploads.mm)',
    ('qsl', 'src/plugin/Tools/Uploads.mm'): 'overview', ('kSyncOrder', 'src/plugin/Tools/'): 'kServiceOrder',
    ('syncLabel', 'src/plugin/Tools/'): 'serviceLabel', ('syncSelected', 'src/plugin/Tools/'): 'serviceSelected',
    ('syncButtons', 'src/plugin/Tools/'): 'overviewButtons', ('syncRefresh', 'src/plugin/Tools/'): 'overviewRefresh',
    ('syncOpen', 'src/plugin/Tools/'): 'overviewOpen',
    # The operating styles, gone 2026-12-24 (bv-13): Elmer follows what you are doing (adif_aids.h's activities).
    'OperatingStyle': 'aids::Activity', 'styleBit': 'aids::activityBit', 'aidsStyle': 'aidsActivity',
    'styleAccent': 'theme::activityAccent',
}
RETIRED_FORMS = {r'\bmw\s*\.\s*view\s*\.\s*style\b': 'mw.view.look', r'\bsetStyle\s*:\s*\(\s*ADIFMap': 'setLook:',
                 r'\bkDock[A-Z]\w*': 'the panel\'s id (adif::layout::k..., adif_layout.h)'}
# Names asked by key or selector (a string literal: valueForKey:, NSSelectorFromString), which nothing would answer any more.
RETIRED_KEYS = {'panelItem': 'panelId'}
# Names private to one file: in code anywhere else they fail (the classes a window host is made of are WindowHost.mm's own; a
# string naming one, a runtime class name, is not code).
PRIVATE = {'ADIFHostPanel': 'src/plugin/Windowing/WindowHost.mm', 'ADIFHostWindow': 'src/plugin/Windowing/WindowHost.mm',
           'ADIFConsoleLayoutItem': 'src/plugin/Windowing/ConsoleToolbar.mm'}
PRIVATE_USE = 'hold windowing::makeHost\'s __kindof NSWindow<ADIFWindowHost> * and ask for a panel by its kind (HostKind)'
# What to use instead, where it isn't PRIVATE_USE.
PRIVATE_USES = {'ADIFConsoleLayoutItem': 'the console\'s toolbar is ADIFConsoleToolbar (Windowing/ConsoleToolbar.h)'}
# View identifiers are lower case (10.1, <surface>.<part>[.<detail>]): each retired one, and the part one was made from.
_LOWERED = (['settings.mapdisplay.' + n for n in ('dayNight', 'greyLine', 'nightNote', 'spotLines', 'parkOutlines', 'sunTime',
                                                    'legendLayout', 'textSize', 'spotMode', 'spotFreq', 'spotAge', 'spotTime', 'spotSnr',
                                                    'spotFade', 'spotRate')] +
            ['settings.headingRule', 'settings.spots.clubsotaWhich', 'settings.spots.pskArea', 'settings.spots.pskCall',
             'settings.spots.pskQuery', 'settings.spots.spotholeDx', 'settings.spots.spotholePrograms', 'map.filter.dxccNeed',
             'map.filter.heardBy', 'map.hoverRings', 'map.spots.dxOnly', 'map.spots.onlyCall', 'map.operatingStyle',
             'frame.actions.addTab', 'frame.actions.oneAbove', 'frame.actions.sideBySide', 'frame.actions.splitDown',
             'frame.actions.splitRight', 'table.newFile', 'table.openFile', 'profile.certificateNote', 'profile.tqslLocation',
             'settings.spots.add.nodeName', 'settings.spots.c1.nodeName', 'settings.apps.a5.followRadio', 'settings.spots.openPanel',
             'settings.station.openPanel'] +
            ['.nodeName', '.noSkimmer', '.followRadio', '.openPanel', '.showPanel'])
RETIRED_IDENTIFIERS = {i: i.lower() for i in _LOWERED}
RETIRED_IDENTIFIERS.update({i.rsplit('.', 1)[-1]: i.rsplit('.', 1)[-1].lower() for i in _LOWERED if i.startswith('settings.mapdisplay.')})
# A Settings page merged into another or given a new key: its sidebar row and its page are the new one's (the old key resolves there:
# Settings/PageTable.mm).
RETIRED_IDENTIFIERS.update({'settings.nav.profiles': 'settings.nav.station', 'settings.page.profiles': 'settings.page.station',
                            'settings.nav.application': 'settings.nav.general', 'settings.page.application': 'settings.page.general',
                            'settings.nav.pota': 'settings.nav.data', 'settings.page.pota': 'settings.page.data',
                            'settings.nav.map': 'settings.nav.data', 'settings.page.map': 'settings.page.data'})
# A Settings card's chevron at the trailing edge, replaced by a disclosure triangle at the leading edge (HIG, Disclosure controls).
RETIRED_IDENTIFIERS.update({'account.chevron': 'account.disclosure', 'profile.chevron': 'profile.disclosure'})
# Sync Activity's parts by its own prefix (once Monitor's).
RETIRED_IDENTIFIERS.update({'monitor.applications': 'activity.applications', 'monitor.applications.open': 'activity.applications.open'})
RETIRED_PREFIXES = {'loggingLayout.': 'console.', 'map.operatingStyle.': 'map.operatingstyle.',
                    'settings.spots.chevron.': 'settings.spots.disclosure.',
                    'settings.apps.chevron.': 'settings.apps.disclosure.', 'settings.sync.chevron.': 'settings.sync.disclosure.',
                    'settings.db.chevron.': 'settings.db.disclosure.'}
# Any view identifier is lower case (10.1: <surface>.<part>[.<detail>]), a new one too: a string literal in src/plugin or tests/harness
# that begins as one and has a capital, unless its capitals are data (ADIF's continent codes and field names, the station facts'
# names, an account's label, a profile's name) or it is a format or a message (a % or a space in it).
VIEW_IDENT = re.compile(r'^(?:map|console|settings|frame|table|profile)\.[^"]*[A-Z]')
DATA_IDENT = re.compile(r'^(?:map\.filter\.continent\.[A-Z]{2}|profile\.(?:field|fact)\.[A-Z_]+|settings\.account\.[^.]+\.[^.]+'
                        r'|settings\.profile\.[A-Za-z]+)$')
# Stored data spelt as a retired part, kept: (file, the literal): why.
STORED = {
    ('src/core/adif_settings.h', '.noSkimmer'): 'the key spotsCluster.<id>.noSkimmer (stored: never renamed)',
    ('tests/adif_tests.cpp', '.noSkimmer'): 'the registry\'s table of keys: spotsCluster.<id>.noSkimmer',
    ('src/plugin/Panels/Spots/ActivationsSpots.mm', 'spotTime'): 'a member of POTA\'s spots (api.pota.app)',
    ('tests/harness/ActivationsSpots.mm', 'spotTime'): 'a member of POTA\'s spots, in the stand-in server\'s',
    ('tests/harness/PanelHosts.mm', 'spotTime'): 'a member of POTA\'s spots, in the stand-in server\'s',
}
# Files retired by name (anywhere in src/plugin): what replaced each.
RETIRED_FILES = {'Workspace': 'Windowing/Console', 'NewQsoPanel': 'Panels/Qso/QsoPanel', 'Accordion': 'UI/Cards',
                 'ToolWindow': 'Tools/TaskWindow, UI/RecordsTable', 'Monitor': 'Services/Capture, Panels/SyncActivity',
                 'Dockable': 'Windowing/WindowHost', 'SettingsPanel': 'Settings/SettingsWindow', 'QsoFieldsPanel': 'Panels/Qso/QsoFieldsWindow',
                 'EnrichPanel': 'Tools/EnrichLogWindow', 'ProfilesPage': 'Settings/Pages/StationPage',
                 'PreferencesPage': 'Settings/Pages/GeneralPage', 'QsoDataPage': 'Settings/Pages/ReferenceDataPage',
                 'PotaPage': 'Settings/Pages/ReferenceDataPage', 'MapPage': 'Settings/Pages/ReferenceDataPage',
                 'OperatingStyles': 'Panels/Qso/Aids (the activities), Windowing/ConsoleToolbar (Offline and Night)'}


def vocabulary_check():
    """Every retired name, identifier and file still in the tree, as 'file:line: what' lines."""
    out = []
    files = sorted(p for top in ('src', 'tests') for p in (ROOT / top).rglob('*')
                   if p.suffix in ('.h', '.mm', '.cpp', '.m') and 'fixtures' not in p.parts)
    names = {(k if isinstance(k, str) else k[0]): (v, None if isinstance(k, str) else k[1]) for k, v in RETIRED.items()}
    token = re.compile(r'\b(' + '|'.join(sorted(names, key=len, reverse=True)) + r')\b')
    forms = [(re.compile(f), v) for f, v in RETIRED_FORMS.items()]
    private = re.compile(r'\b(' + '|'.join(PRIVATE) + r')\b')
    kept = set()
    for p in files:
        rel = p.relative_to(ROOT).as_posix()
        src = p.read_text(encoding='utf-8')
        code = code_only(src)
        line = lambda offset: src.count('\n', 0, offset) + 1
        for m in token.finditer(code):
            new, scope = names[m.group(1)]
            if scope is None or rel.startswith(scope):
                out.append(f'{rel}:{line(m.start())}: {m.group(1)} is retired: {new} (docs/design/WINDOWING_ARCHITECTURE.md, 10.1)')
        for rx, new in forms:
            for m in rx.finditer(code):
                out.append(f'{rel}:{line(m.start())}: {m.group(0)} is retired: {new} (docs/design/WINDOWING_ARCHITECTURE.md, 10.1)')
        for m in private.finditer(code):
            if rel != PRIVATE[m.group(1)]:
                out.append(f'{rel}:{line(m.start())}: {m.group(1)} is private to {PRIVATE[m.group(1)]}: '
                           f'{PRIVATE_USES.get(m.group(1), PRIVATE_USE)} '
                           f'(docs/design/WINDOWING_ARCHITECTURE.md, 10.2)')
        for offset, s in literals(src):
            if s in RETIRED_KEYS:
                out.append(f'{rel}:{line(offset)}: "{s}" is retired, asked by key or selector: "{RETIRED_KEYS[s]}" '
                           f'(docs/design/WINDOWING_ARCHITECTURE.md, 10.1)')
            new = RETIRED_IDENTIFIERS.get(s) or next((n + s[len(o):] for o, n in RETIRED_PREFIXES.items() if s.startswith(o)), None)
            if new and (rel, s) in STORED:
                kept.add((rel, s))
            elif new:
                out.append(f'{rel}:{line(offset)}: "{s}" is a retired identifier: "{new}" (lower case, docs/design/WINDOWING_ARCHITECTURE.md, 10.1)')
            elif rel.startswith(('src/plugin/', 'tests/harness/')) and VIEW_IDENT.match(s) and not DATA_IDENT.match(s) and \
                    '%' not in s and ' ' not in s:
                out.append(f'{rel}:{line(offset)}: "{s}" is a view identifier not in lower case: "{s.lower()}" '
                           f'(docs/design/WINDOWING_ARCHITECTURE.md, 10.1)')
    for rel, s in sorted(set(STORED) - kept):
        out.append(f'{rel}: "{s}" is kept in STORED but is no longer there: remove its line from tools/check_layers.py')
    for p in sorted(PLUGIN.rglob('*')):
        if p.stem in RETIRED_FILES and p.suffix in ('.h', '.mm'):
            out.append(f'{p.relative_to(ROOT).as_posix()}: a retired file: {RETIRED_FILES[p.stem]} (docs/design/WINDOWING_ARCHITECTURE.md, 10.1)')
    return out


NETWORK = 'src/plugin/Foundation/Network.mm'
NETWORK_MAKERS = re.compile(r'\b(sessionWithConfiguration|sharedSession|NSURLSessionConfiguration|NSURLConnection|NSURLDownload|'
                            r'CFHTTPMessageCreateRequest|CFReadStreamCreateForHTTPRequest)\b')
PROJECT_ADDRESS = 'github.com/ssamjung2/Nextpad_plus_plus_ADIFLint'


def network_check():
    """Every session made, User-Agent set or project address spelt outside Foundation/Network.mm, as 'file:line: what' lines."""
    out = []
    for p in sorted(p for p in (ROOT / 'src').rglob('*') if p.suffix in ('.h', '.mm', '.cpp', '.m')):
        rel = p.relative_to(ROOT).as_posix()
        if rel == NETWORK:
            continue
        src = p.read_text(encoding='utf-8')
        line = lambda offset: src.count('\n', 0, offset) + 1
        for m in NETWORK_MAKERS.finditer(code_only(src)):
            out.append(f'{rel}:{line(m.start())}: {m.group(1)}: requests go through Network.h\'s sessions (ADIFSession), '
                       f'which send the one User-Agent (docs/design/WINDOWING_ARCHITECTURE.md, 10.5)')
        for offset, text in literals(src):
            if 'user-agent' in text.lower():
                out.append(f'{rel}:{line(offset)}: "{text}": the User-Agent is the sessions\' alone (Network.h, ADIFUserAgent)')
            if PROJECT_ADDRESS in text:
                out.append(f'{rel}:{line(offset)}: "{text}": the project\'s address is Network.h\'s ADIFProjectURL '
                           f'(ADIFProjectPage for a file of it)')
    return out


def main():
    found = violations()
    if '--list' in sys.argv:
        print('\n'.join(sorted(found)))
        return
    wrong = writes()
    for w in wrong:
        print(f'write check: {w}')
    keys = settings_check()
    for k in keys:
        print(f'settings check: {k}')
    words = vocabulary_check()
    for w in words:
        print(f'vocabulary check: {w}')
    asking = network_check()
    for a in asking:
        print(f'network check: {a}')
    allowed = set()
    if EXCEPTIONS.exists():
        for line in EXCEPTIONS.read_text(encoding='utf-8').splitlines():
            line = line.split('#', 1)[0].strip()
            if line:
                allowed.add(line)
    new, gone = sorted(found - allowed), sorted(allowed - found)
    for v in new:
        print(f'layer check: {v} goes up a layer or across content (section 10.3)')
    for v in gone:
        print(f'layer check: {v} is listed in tools/layer_exceptions.txt but no longer exists: remove the line')
    if new or gone or wrong or keys or words or asking:
        sys.exit(1)
    print(f'layer check: no new import against the layers ({len(allowed)} listed exceptions to remove)')
    print('write check: a document\'s text is written only by editor::applyEdits (Editor/Lint.mm), after its version check')
    print(f'settings check: {len(registry()[0])} declarations, each key read and written only through its declaration (adif_settings.h)')
    print(f'vocabulary check: none of {len(RETIRED) + len(RETIRED_FORMS)} retired names, '
          f'{len(RETIRED_IDENTIFIERS) + len(RETIRED_PREFIXES) + len(RETIRED_KEYS)} identifiers or keys, or {len(RETIRED_FILES)} files '
          f'({len(STORED)} stored spellings kept); {len(PRIVATE)} names private to their file')
    print('network check: every request goes through Network.h\'s sessions, one User-Agent and one project address (Network.mm)')


if __name__ == '__main__':
    main()
