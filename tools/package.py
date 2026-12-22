"""Create a portable source listing and Windows ZIP with an integrity manifest."""
from __future__ import annotations

from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
LISTING = ROOT / 'docs/Source.md'
OUTPUT = ROOT / 'build/Skybreak-Windows.zip'
START = ['README.md', 'LICENSE.txt', 'requirements.txt', 'Play Skybreak.cmd', 'Fly with hands.cmd',
         'build/Skybreak.exe', '.gitignore']
LANGUAGES = {'.gd': 'gdscript', '.gdshader': 'glsl', '.godot': 'ini', '.cfg': 'ini',
             '.tscn': 'ini', '.py': 'python', '.ps1': 'powershell', '.cmd': 'bat',
             '.json': 'json', '.svg': 'xml', '.import': 'ini', '.uid': 'text', '.nsi': 'nsis'}
GROUPS = ['Hands', 'Client', 'Flight', 'Aircraft', 'Archipelago', 'Combat', 'Squadrons',
          'Interface', 'Missions and progression', 'Sound', 'Rendering', 'Release and tests']


def files():
    items = [ROOT / p for p in START]
    for folder in ['game', 'gesture', 'tools', 'docs']:
        for file in sorted((ROOT / folder).rglob('*')):
            if any(p.startswith('.') or p == '__pycache__' for p in file.relative_to(ROOT).parts):
                continue
            if not file.is_file() or file.suffix in {'.log', '.pyc', '.tmp', '.download'}:
                continue
            if file != LISTING:
                items.append(file)
    return items


def group(path):
    rel = path.relative_to(ROOT).as_posix()
    if rel.startswith('gesture/') or path.name in ('requirements.txt', 'setup_tracker.ps1'):
        return 1
    for pattern, index in [('ui/post.', 11), ('art/check_combat.', 6), ('world/', 5),
                           ('art/', 4), ('fonts/', 8), ('ui/', 8), ('audio/', 10),
                           ('flight_test.', 3), ('profile_test.', 9), ('mission_test.', 9),
                           ('/core/flight.', 3), ('/core/input.', 2), ('/core/combat.', 6),
                           ('/core/effects.', 6), ('/core/squad.', 7), ('/core/sound.', 10),
                           ('/core/graphics.', 11), ('/core/profile.', 9), ('/core/mission.', 9),
                           ('tools/audio.py', 10), ('game/data/', 2), ('game/main.', 2),
                           ('game/project.godot', 2), ('game/icon.svg', 8)]:
        if pattern in rel:
            return index
    return 12


def make_listing(items):
    code = [p for p in items if p.suffix in LANGUAGES or p.name in ('requirements.txt', '.gitignore')]
    fence = chr(96) * 4
    with LISTING.open('w', encoding='utf-8', newline='\n') as book:
        book.write('# Skybreak • Complete source by work package\n\n')
        book.write('Paths start at the extracted Skybreak project root. Each listing contains one whole file. ')
        book.write('The project includes the binaries, media and licenses listed in [Assets](Assets.md). ')
        book.write('For setup and controls see the [Windows guide](../README.md).\n')
        for n, name in enumerate(GROUPS, 1):
            book.write(f'\n## WP{n} • {name}\n')
            for path in sorted(p for p in code if group(p) == n):
                relative = path.relative_to(ROOT).as_posix()
                lang = LANGUAGES.get(path.suffix, 'text')
                source = path.read_text(encoding='utf-8-sig')
                assert fence not in source
                book.write(f'\n### Skybreak/{relative}\n\n{fence}{lang}\n')
                book.write(source if source.endswith('\n') else source + '\n')
                book.write(fence + '\n')
    print(len(code), 'complete text files in', LISTING.name)


def package():
    items = files()
    make_listing(items)
    items.append(LISTING)
    manifest = []
    with ZipFile(OUTPUT, 'w', compression=ZIP_DEFLATED, compresslevel=6) as archive:
        for item in items:
            relative = item.relative_to(ROOT).as_posix()
            data = item.read_bytes()
            manifest.append(f'{sha256(data).hexdigest()}  {relative}\n')
            archive.writestr('Skybreak/' + relative, data)
        archive.writestr('Skybreak/SHA256SUMS.txt', ''.join(manifest))
    with ZipFile(OUTPUT) as archive:
        assert len(archive.namelist()) == len(set(archive.namelist())) == len(items) + 1
        for line in manifest:
            expected, name = line.rstrip().split('  ', 1)
            if sha256(archive.read('Skybreak/' + name)).hexdigest() != expected:
                raise ValueError(name)
    print('Verified', len(items), 'files in', OUTPUT.name, OUTPUT.stat().st_size, 'bytes')


if __name__ == '__main__':
    package()
