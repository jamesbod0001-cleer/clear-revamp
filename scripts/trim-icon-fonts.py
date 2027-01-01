#!/usr/bin/env python3
"""Trims the Phosphor icon fonts in a Flutter web build to the icons the source actually uses.

Flutter's own icon tree-shaking keeps ~90% of these fonts because they carry text ligatures, so every
customer downloaded ~1 MB of unused icons on first load. Usage: trim-icon-fonts.py <build/web> <src dir>...
Needs fontTools (pip install fonttools). Fails loudly rather than shipping a font with missing icons.

A style the source uses no icon of (Light and Thin today) is also taken out of FontManifest.json: the web engine
downloads every font in that list before the first frame, so an unused style still cost a request on a slow
network. Using one of its icons again puts it back on the next build."""
import glob, json, os, pathlib, re, sys
from fontTools import subset
from fontTools.ttLib import TTFont

build, sources = pathlib.Path(sys.argv[1]), [pathlib.Path(p) for p in sys.argv[2:]]
pkg = pathlib.Path(sorted(glob.glob(os.path.expanduser('~/.pub-cache/git/phosphor_icons-*/lib/src')))[-1])
styles = {'Regular': 'Phosphor.ttf', 'Bold': 'Phosphor-Bold.ttf', 'Fill': 'Phosphor-Fill.ttf',
          'Duotone': 'Phosphor-Duotone.ttf', 'Light': 'Phosphor-Light.ttf', 'Thin': 'Phosphor-Thin.ttf'}
text = '\n'.join(f.read_text() for d in sources for f in d.rglob('*.dart'))
fonts_dir = build / 'assets/packages/phosphor_flutter/lib/fonts'
before = after = 0
unused = []
for style, file in styles.items():
    path = fonts_dir / file
    if not path.exists():
        continue
    src = (pkg / f'phosphor_icons_{style.lower()}.dart').read_text()
    codes = dict(re.findall(r'static const (\w+) = IconData\((0x[0-9a-f]+)', src))
    used = set(re.findall(rf'PhosphorIcons{style}\.([a-zA-Z0-9]+)', text))
    missing = used - codes.keys()
    if missing:
        sys.exit(f'{file}: unknown icons {sorted(missing)}')
    if not used:
        unused.append(f'packages/phosphor_flutter/lib/fonts/{file}')
    points = {int(codes[n], 16) for n in used}
    if style == 'Duotone':  # faint second layer of each two-tone icon
        layers = dict(re.findall(r'(0x[0-9a-f]+): IconData\((0x[0-9a-f]+)', src.split('secondaryFor')[1]))
        points |= {int(layers[codes[n]], 16) for n in used if codes[n] in layers}
    points.add(0x20)
    before += path.stat().st_size
    options = subset.Options()
    options.layout_features = []      # drop the text ligatures that defeat Flutter's trimming
    options.hinting = False
    options.name_IDs = ['*']
    options.notdef_outline = True
    font = TTFont(path)
    sub = subset.Subsetter(options)
    sub.populate(unicodes=points)
    sub.subset(font)
    font.save(path)
    kept = set(TTFont(path).getBestCmap())
    lost = points - kept
    if lost and style != 'Duotone':
        sys.exit(f'{file}: lost glyphs {sorted(hex(p) for p in lost)}')
    after += path.stat().st_size
    print(f'{file}: {len(used)} icons, {path.stat().st_size // 1024} KB')
print(f'Icon fonts: {before // 1024} KB -> {after // 1024} KB')
manifest_path = build / 'assets/FontManifest.json'
manifest = json.loads(manifest_path.read_text())
kept = [f for f in manifest if not (f['fonts'] and all(a['asset'] in unused for a in f['fonts']))]
for f in manifest:
    if f not in kept:
        print(f'{f["family"]}: no icons used, not loaded at start-up')
manifest_path.write_text(json.dumps(kept, separators=(',', ':')))
