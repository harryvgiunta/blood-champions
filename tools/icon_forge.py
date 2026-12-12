"""Rebuild the solid rewards, their 256px ability icons and the upgrade atlas.

    python tools/icon_forge.py

Blender 5.1 (IRONWOOD_BLENDER), NumPy and Pillow. No downloads or earlier
bakes. Review the contact sheets under .runtime/reward-forge before import.
"""
import json
import re
import shutil
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

from build_portal_seals import ROOT, SEED, blender_path, paint

WORK = ROOT / '.runtime/reward-forge'
PROPS = ROOT / 'assets/props/gates'
UI = ROOT / 'assets/ui'
CELL = 192
COLUMNS = 15


def ids(path):
    source = (ROOT / 'scripts' / path).read_text(encoding='utf-8')
    return re.findall(r'"id":\s*"([a-z0-9_]+)"', source)


def strike(photo, tint):
    """Hold a dark keyline around the real cutout, including its inner holes.
    The soft gem-coloured reflection sits behind it, never across the metal.
    """
    alpha = photo.getchannel('A')
    left, top, right, bottom = alpha.getbbox()
    if min(left, top, photo.width - right, photo.height - bottom) < 8:
        raise ValueError('Cast runs outside its register')
    glow = Image.new('RGBA', photo.size, '#' + tint)
    glow.putalpha(alpha.filter(ImageFilter.GaussianBlur(11)).point(lambda v: v * .47))
    ink = Image.new('RGBA', photo.size, '#0b0c14')
    line = alpha.filter(ImageFilter.MaxFilter(7)).filter(ImageFilter.GaussianBlur(1.1))
    ink.putalpha(line.point(lambda v: v * .95))
    glow.alpha_composite(ink)
    face = photo.convert('RGB').filter(ImageFilter.UnsharpMask(1.6, 62, 4))
    face.putalpha(alpha)
    glow.alpha_composite(face)
    return glow


def develop(abilities, mods):
    report = json.loads((WORK / 'reward_badges.json').read_text(encoding='utf-8'))
    sheet = Image.open(WORK / 'tray.png').convert('RGBA')
    rows = (len(mods) + COLUMNS - 1) // COLUMNS
    atlas = Image.new('RGBA', (CELL * COLUMNS, CELL * rows))
    layout = {}
    for page, names in [('abilities', abilities), ('upgrades', mods)]:
        cols = 9 if page == 'abilities' else 14
        board = Image.new('RGB', (cols * 124, ((len(names)+cols-1)//cols) * 135), '#12181c')
        pen = ImageDraw.Draw(board)
        for i, name in enumerate(names):
            badge = report['badges'][name]
            x, y = badge.pop('tray')
            photo = strike(sheet.crop((x, y, x + 256, y + 256)), badge['tint'])
            if page == 'abilities':
                photo.save(UI / 'abilities' / (name + '.png'))
            else:
                x, y = i % COLUMNS * CELL, i // COLUMNS * CELL
                layout[name] = [x, y, CELL, CELL]
                atlas.paste(photo.resize((CELL, CELL), Image.Resampling.LANCZOS), (x, y))
            x, y = i % cols * 124, i // cols * 135
            pen.rectangle((x+1, y+1, x+122, y+133), '#222c32')
            thumb = photo.resize((108, 108), Image.Resampling.LANCZOS)
            board.paste(thumb, (x+8, y+2), thumb)
            pen.text((x+62, y+119), name.replace('_', ' ').title(), '#edd6a9', anchor='mm')
        board.save(WORK / (page + '.png'))
    atlas.save(UI / 'inventory/motifs.png')
    (UI / 'inventory/motifs.json').write_text(json.dumps({'blender': report['blender'],
        'regions': layout}, indent=1) + '\n', encoding='utf-8')
    shutil.copyfile(WORK / 'reward_badges.glb', PROPS / 'reward_badges.glb')
    (PROPS / 'reward_badges.json').write_text(json.dumps(report, indent=1) + '\n', encoding='utf-8')
    print(len(abilities), 'ability portraits,', len(layout), 'upgrade portraits,',
          report['triangles'], 'triangles,', report['bytes'], 'bytes')


def main():
    abilities = ids('ability_rules.gd')
    mods = ids('roguelite/mod_catalog.gd')
    WORK.mkdir(parents=True, exist_ok=True)
    (WORK / 'order.json').write_text(json.dumps(abilities + mods), encoding='utf-8')
    paint(WORK)
    subprocess.run([str(blender_path()), '--background', '--factory-startup', '--python-exit-code', '1',
                    '--python', str(ROOT / 'tools/prepare_reward_badges.py'), '--', str(WORK), str(SEED)],
                   cwd=ROOT, check=True)
    develop(abilities, mods)


if __name__ == '__main__':
    main()
