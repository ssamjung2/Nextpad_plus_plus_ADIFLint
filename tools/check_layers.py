#!/usr/bin/env python3
"""Checks that the plugin's files import only the layers below them (docs/WINDOWING_ARCHITECTURE.md, section 10.3).

    python3 -I tools/check_layers.py            # fails on an import that goes up a layer or across content
    python3 -I tools/check_layers.py --list     # prints every such import, as exception lines

The layers of src/plugin, lowest first: Foundation, Services, UI, Windowing, then the content (each folder of Panels/,
Settings/, Tools/ and Editor/ a unit of its own), then the shell (the files at the top of src/plugin). A file may import
its own unit and any lower layer. Content units don't import each other: they reach another panel through panels::, a
command, a notification or a model in Services.

tools/layer_exceptions.txt lists the imports that break this today, one "importer -> imported" a line, each group
under the step that removes it. An import that breaks the rule and isn't listed fails the check; so does a listed one
that no longer exists, so the list only shrinks.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PLUGIN = ROOT / 'src' / 'plugin'
EXCEPTIONS = ROOT / 'tools' / 'layer_exceptions.txt'
LAYERS = {'Foundation': 1, 'Services': 2, 'UI': 3, 'Windowing': 4}
CONTENT, SHELL = 5, 6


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


def main():
    found = violations()
    if '--list' in sys.argv:
        print('\n'.join(sorted(found)))
        return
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
    if new or gone:
        sys.exit(1)
    print(f'layer check: no new import against the layers ({len(allowed)} listed exceptions to remove)')


if __name__ == '__main__':
    main()
