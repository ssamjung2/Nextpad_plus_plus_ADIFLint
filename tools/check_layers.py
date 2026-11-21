#!/usr/bin/env python3
"""Checks that the plugin's files import only the layers below them (docs/WINDOWING_ARCHITECTURE.md, section 10.3), and that
the log's text is written in one place only (section 10.5, "Write to the log").

    python3 -I tools/check_layers.py            # fails on an import that goes up a layer or across content, or a write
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


def main():
    found = violations()
    if '--list' in sys.argv:
        print('\n'.join(sorted(found)))
        return
    wrong = writes()
    for w in wrong:
        print(f'write check: {w}')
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
    if new or gone or wrong:
        sys.exit(1)
    print(f'layer check: no new import against the layers ({len(allowed)} listed exceptions to remove)')
    print('write check: a document\'s text is written only by editor::applyEdits (Editor/Lint.mm), after its version check')


if __name__ == '__main__':
    main()
