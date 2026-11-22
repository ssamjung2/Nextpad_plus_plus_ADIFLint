#!/usr/bin/env python3
"""Checks that the plugin's files import only the layers below them (docs/WINDOWING_ARCHITECTURE.md, section 10.3), that
the log's text is written in one place only (section 10.5, "Write to the log"), and that every setting is read and written
through its declaration in the settings registry (section 10.5, "Read or write a setting").

    python3 -I tools/check_layers.py            # fails on an import that goes up a layer or across content, a write, or a key
    python3 -I tools/check_layers.py --list     # prints every such import, as exception lines

The layers of src/plugin, lowest first: Foundation, Services, UI, Windowing, then the content (each folder of Panels/,
Settings/, Tools/ and Editor/ a unit of its own), then the shell (the files at the top of src/plugin). A file may import
its own unit and any lower layer. Content units don't import each other: they reach another panel through panels::, a
command, a notification or a model in Services.

tools/layer_exceptions.txt lists the imports that break this today, one "importer -> imported" a line, each group
under the step that removes it. An import that breaks the rule and isn't listed fails the check; so does a listed one
that no longer exists, so the list only shrinks.

Writing to the log: a document's text changes only in editor::applyEdits (Editor/Lint.mm), which writes nothing unless the
document is still the version its edits were worked out from (adifhost::current); adifhost::apply and applyEdits reach it.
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
          'SCI_REPLACETARGETRE', 'SCI_UNDO', 'SCI_REDO', 'SCI_CUT', 'SCI_PASTE', 'SCI_CLEAR', 'SCI_REPLACERECTANGULAR',
          'SCI_DELETEBACK', 'SCI_DELETEBACKNOTLINE', 'SCI_DELWORDLEFT', 'SCI_DELWORDRIGHT', 'SCI_DELWORDRIGHTEND',
          'SCI_DELLINELEFT', 'SCI_DELLINERIGHT', 'SCI_LINEDELETE', 'SCI_LINECUT', 'SCI_LINEDUPLICATE', 'SCI_LINETRANSPOSE',
          'SCI_LINEREVERSE', 'SCI_SELECTIONDUPLICATE', 'SCI_LOWERCASE', 'SCI_UPPERCASE', 'SCI_NEWLINE', 'SCI_FORMFEED',
          'SCI_TAB', 'SCI_BACKTAB', 'SCI_MOVESELECTEDLINESUP', 'SCI_MOVESELECTEDLINESDOWN', 'SCI_LINESJOIN', 'SCI_LINESSPLIT',
          'SCI_CONVERTEOLS', 'SCI_SETDOCPOINTER', 'SCI_AUTOCCOMPLETE', 'SCI_SETLINEINDENTATION']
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
    'ADIFCurrentQsoChangedNotification': 'the QSO New QSO is making',
    'ADIFDatabaseChangedNotification': 'the local database',
    'ADIFDocumentChangedNotification': 'the active log, checked again',
    'ADIFIotaGroupsChangedNotification': 'the IOTA groups downloaded',
    'ADIFLanguageChangedNotification': "the language in use (its table loaded; Nextpad++'s own moves it too)",
    'ADIFMapDetailChangedNotification': 'the map detail downloaded',
    'ADIFMapLookShownNotification': "the Map showed its look again (its layers and home, which Map Display's page follows)",
    'ADIFOpportunitiesChangedNotification': "Chasing's opportunities ranked afresh",
    'ADIFPanelClosedInConsoleNotification': 'a panel closed in the console',
    'ADIFPanelShownNotification': 'a panel shown or hidden',
    'ADIFParkOutlinesChangedNotification': 'park outlines downloaded or removed',
    'ADIFPotaParksChangedNotification': 'the POTA parks downloaded',
    'ADIFQsoLoggedNotification': 'a QSO logged',
    'ADIFRadioChangedNotification': "the radio's state and status",
    'ADIFShortcutsRestoredNotification': 'the kept shortcuts put on the menus again',
    'ADIFSolarChangedNotification': 'space weather',
    'ADIFSpecUpdateChangedNotification': "the ADIF version check's state and its result",
    'ADIFSpotsChangedNotification': 'the spots',
    'ADIFSyncChangedNotification': "the pipelines and their activity",
    'NSControlTextDidChangeNotification': "AppKit's, posted for a field filled in code",
}
# Retired: each told a setting's change, which the registry's notification now tells.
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
    declared = re.compile(r'^&?\s*(?:adif::)?settings::(?:' + names_re + r')\b(?:\s*\.\s*(?:of\s*\.\s*)?spec\b(?:\s*\(\s*\))?|\s*\.\s*key\s*\(\s*\))?$')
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
                    out.append(f'{rel}:{line(m.start())}: {what} posted: a setting\'s change is told by the registry (ADIFSettingChangedNotification); '
                               f'data or a state is named in tools/check_layers.py\'s NOTIFICATIONS')
    for name, kind, key, suffix, state, line in decls:
        if not reads[name] and state not in ('stored', 'dropped'):
            out.append(f'{rel_h}:{line}: {name} ({key}) is declared but nothing reads it: read it, remove it, or mark it State::stored')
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
    if new or gone or wrong or keys:
        sys.exit(1)
    print(f'layer check: no new import against the layers ({len(allowed)} listed exceptions to remove)')
    print('write check: a document\'s text is written only by editor::applyEdits (Editor/Lint.mm), after its version check')
    print(f'settings check: {len(registry()[0])} declarations, each key read and written only through its declaration (adif_settings.h)')


if __name__ == '__main__':
    main()
