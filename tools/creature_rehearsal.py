"""Rehearse every field-admin mob/role/rank against a live possessed quarry.

python tools/creature_rehearsal.py                              # full rendered matrix
python tools/creature_rehearsal.py --ids wild_wolf --ranks normal
python tools/creature_rehearsal.py --headless                   # no art claims
python tools/creature_rehearsal.py --sheet-only .runtime/creature_rehearsal/take-...

Capture and both worlds use 60 Hz simulation. Network-copy means production
constructor, snapshot and event playback via serialized in-process loopback,
not two ENet processes. Sheets bin compatible rigs; every real ID still runs.
"""
import argparse
import csv
import json
import os
from pathlib import Path
import subprocess
import tempfile

from run_tests import ROOT, engine_path


def summarize(out, images):
    manifest = json.loads((out / 'manifest.json').read_text(encoding='utf-8'))
    groups = {}
    rows = []
    for item in manifest['cases']:
        case = json.loads((out / item['record']).read_text(encoding='utf-8'))
        samples, motion = case['samples'], case.get('motion', {})
        cells = [samples.get(f'{peer}_{beat}', {}) for peer in ('host', 'guest') for beat in ('load', 'contact', 'recover')]
        rows.append([case['id'], case['rank'], case['action'], motion.get('grounded_gait_m'),
                     motion.get('metres_per_cycle'), motion.get('ground_ticks'), cells[1].get('reach_m'),
                     case.get('contact_hp_paid'), *[cell.get('tick') for cell in cells], item['record'], '; '.join(item['errors'])])
        if images and any(cell.get('jpg') for cell in cells):
            groups.setdefault(case['art_bin'], (case, cells))
    with (out / 'matrix.csv').open('w', newline='', encoding='utf-8') as stream:
        writer = csv.writer(stream)
        writer.writerow(['id', 'rank', 'action', 'grounded_travel_m', 'm_per_gait_cycle', 'ground_ticks',
                         'host_contact_gap_m', 'paid_hp', 'host_load', 'host_contact', 'host_recover',
                         'guest_load', 'guest_contact', 'guest_recover', 'record', 'errors'])
        writer.writerows(rows)
    if groups:
        from PIL import Image, ImageDraw, ImageOps
        samples = list(groups.values())
        w, h = 240, 135
        for i in range(0, len(samples), 6):
            page = samples[i:i+6]
            board = Image.new('RGB', (6*w, len(page)*(h+42)), '#1c2026')
            ink = ImageDraw.Draw(board)
            for j, (case, cells) in enumerate(page):
                y = j*(h+42)
                ink.text((4,y+2), f"{case['id']} / {case['rank']} / {case['action']}", fill='white')
                for k, cell in enumerate(cells):
                    if 'jpg' not in cell:
                        continue
                    with Image.open(out / cell['jpg']) as raw:
                        board.paste(ImageOps.contain(raw.convert('RGB'), (w,h)), (k*w, y+18))
                    peer = 'host' if k < 3 else 'copy'
                    beat = ('load', 'contact', 'recover')[k%3]
                    ink.text((k*w+4,y+h+20), f"{peer} {beat} +{cell['tick']}t", fill='#e9ce99')
            board.save(out / f'sheet_{i//6+1:03d}.jpg', quality=91)
    return manifest


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--ids', default='', help='comma-separated catalog IDs; default all')
    p.add_argument('--ranks', default='', help='comma-separated ranks; default all supported')
    p.add_argument('--out', type=Path, default=ROOT / '.runtime/creature_rehearsal')
    p.add_argument('--headless', action='store_true', help='measure gameplay only; no image evidence')
    p.add_argument('--all-images', action='store_true', help='save images for every case, not one per art bin')
    p.add_argument('--no-sheets', action='store_true', help='no Pillow required')
    p.add_argument('--sheet-only', type=Path)
    p.add_argument('--size', default='640x360')
    p.add_argument('--timeout', type=int, default=14400, help='wall-clock seconds; complete rendered runs are large')
    args = p.parse_args()
    if args.sheet_only:
        summarize(args.sheet_only, not args.no_sheets)
        return
    dest = args.out.expanduser().resolve()
    dest.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix='take-', dir=dest))
    binary = Path(engine_path()).expanduser()
    if binary.name.endswith('_console.exe'):
        renderer = binary.with_name(binary.name.removesuffix('_console.exe') + '.exe')
        if renderer.is_file():
            binary = renderer
    print(f'Creature rehearsal: {out}', flush=True)
    with tempfile.TemporaryDirectory(prefix='blood-creature-profile-') as tmp:
        env = dict(os.environ, APPDATA=tmp, LOCALAPPDATA=tmp, HOME=tmp, XDG_DATA_HOME=tmp,
                   XDG_CONFIG_HOME=tmp, XDG_CACHE_HOME=tmp, IRONWOOD_MOUSE_CAPTURE='0',
                   IRONWOOD_CREATURE_PROFILE=tmp, IRONWOOD_CREATURE_OUT=str(out),
                   IRONWOOD_CREATURE_IDS=args.ids, IRONWOOD_CREATURE_RANKS=args.ranks,
                   IRONWOOD_CREATURE_ALL_IMAGES=str(int(args.all_images)))
        display = ['--headless'] if args.headless else ['--windowed', '--resolution', args.size, '--disable-vsync']
        cmd = [str(binary), '--path', str(ROOT), *display, '--fixed-fps', '60', '--script',
               'res://tools/creature_rehearsal.gd', '--', '--no-mouse-capture']
        log = out / 'godot.log'
        try:
            with log.open('wb') as sink:
                run = subprocess.run(cmd, cwd=ROOT, env=env, stdout=sink, stderr=subprocess.STDOUT, timeout=args.timeout)
        except subprocess.TimeoutExpired:
            raise SystemExit(f'Timed out; completed row JSONs and log preserved in {out}') from None
    text = log.read_text(encoding='utf-8', errors='replace')
    if not (out / 'manifest.json').is_file() or 'CREATURE_MATRIX_END ' not in text:
        raise SystemExit(f'Incomplete run. Inspect {log}\n{text[-3000:]}')
    manifest = summarize(out, not (args.no_sheets or args.headless))
    expected = {(r['id'], rank) for r in manifest['catalog'] for rank in r['ranks']
                if (not args.ids or r['id'] in args.ids.split(',')) and (not args.ranks or rank in args.ranks.split(','))}
    actual = {(r['id'], r['rank']) for r in manifest['cases']}
    if run.returncode or manifest['failed'] or 'ERROR:' in text or expected != actual or not actual:
        raise SystemExit(f"Failed: {manifest['failed']} encounter(s); missing {sorted(expected-actual)}. Inspect {out / 'matrix.csv'} and {log}")
    print(f"{len(actual)} catalog ID/ranks, {len(manifest['cases'])} encounter(s). Inspect {out}")


if __name__ == '__main__':
    main()
