"""Film the seated player in Hearthstead, using a fresh disposable profile.

    python tools/weapon_rest_rehearsal.py
    python tools/weapon_rest_rehearsal.py --pack .runtime/staged/game.pck
    python tools/weapon_rest_rehearsal.py --only crossbow staff sword_great
    python tools/weapon_rest_rehearsal.py --pack before.pck --prior-ready

Requires a display, Pillow and the project Godot binary (or GODOT_PATH). No
source-game fallback when inspecting a PCK. Each run prints its own take
folder. ready-rest.png, handoffs.png and the family WebPs are for human review.
--prior-ready is a negative control, NOT acceptance of a build with no rest.
"""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from PIL import Image, ImageDraw, ImageStat

from run_tests import ROOT, engine_path


DRIVERS = ('weapon_rest_rehearsal.gd', 'weapon_rest_geometry.gd', 'replay_entry.gd')
BEATS = ('ready', 'before_delay', 'settling', 'rest', 'press', 'action', 'rest_again', 'step', 'moving')


def digest(path):
    with path.open('rb') as src:
        h = hashlib.sha256()
        for chunk in iter(lambda: src.read(1024 * 1024), b''):
            h.update(chunk)
        return h.hexdigest()


def panel(dest, rows, beats, tile, columns, name):
    """Each group is one kit. Never crop/rotate/register a pose for comparison."""
    label = 33
    width = tile * len(beats)
    sheet = Image.new('RGB', (columns * width, math.ceil(len(rows) / columns) * (tile + label)), '#212328')
    pen = ImageDraw.Draw(sheet)
    for i, row in enumerate(rows):
        y = (i // columns) * (tile + label)
        for j, beat in enumerate(beats):
            x = (i % columns) * width + j * tile
            with Image.open(dest / row['beats'][beat]['png']) as src:
                sheet.paste(src.convert('RGB').resize((tile, tile), Image.Resampling.LANCZOS), (x, y))
            pen.text((x + 4, y + tile), beat.upper(), fill='#faf3da')
            if not j:
                pen.text((x + 4, y + tile + 15), row['family'] + ' / ' + row['key'], fill='#d1c6a6')
    sheet.save(dest / name)


def motion(dest, row):
    """10 Hz exposures plus exact beat frames; explicitly mark the recovery cut."""
    frames, times = [], []
    seq = row['sequence']
    beat = ''
    for i, item in enumerate(seq):
        beat = item.get('beat', beat)
        with Image.open(dest / item['png']) as src:
            frame = src.convert('RGB').resize((368, 368), Image.Resampling.LANCZOS)
        draw = ImageDraw.Draw(frame)
        draw.rectangle((0, 344, 368, 368), fill='#212328')
        draw.text((4, 350), f"{row['key']} | {beat} | tick {item['tick']}", fill='white')
        frames.append(frame)
        next_tick = seq[i + 1]['tick'] if i + 1 < len(seq) else item['tick'] + 30
        times.append(min(800, max(16, round((next_tick - item['tick']) * 1000 / 60))))
    frames[0].save(dest / f"{row['family']}.webp", save_all=True, append_images=frames[1:],
                   duration=times, loop=0, quality=78, method=2)


def inspect(dest, report, only, prior):
    errors = list(report['errors'])
    rows = report['takes']
    keys = [row['key'] for row in rows]
    if not rows or len(keys) != len(set(keys)):
        errors.append('missing or duplicate takes')
    if not only:
        expected = set(report['catalog'])
        observed = {row['main'] for row in rows if row['main'] and not row['off']}
        if not expected or observed != expected or not {'dual', 'focus', 'torch', 'shield', 'empty'} <= {r['family'] for r in rows}:
            errors.append('incomplete catalog or hand-pair matrix')
    kept = {}
    for row in rows:
        errors.extend(f"{row['key']}: {msg}" for msg in row['errors'])
        if set(row['beats']) != set(BEATS):
            errors.append(f"{row['key']}: incomplete capture")
            continue
        kept.setdefault(row['family'], row)
        for beat in BEATS:
            with Image.open(dest / row['beats'][beat]['png']) as image:
                if image.size != (576, 576) or max(ImageStat.Stat(image.convert('RGB')).stddev) < 4:
                    errors.append(f"{row['key']}/{beat}: invalid viewport capture")
        # The pre-change build should reproduce its own prior pose at the
        # same clip clock. Do not label a new build a negative control.
        if prior and row['main']:
            delta = row['idle_delta']
            if delta['wrist_m_at_unit_scale'] >= .035 or delta['weapon_m_at_unit_scale'] >= .055:
                errors.append(f"{row['key']}: prior READY not reproduced at the matched clock")
    reps = list(kept.values())
    if reps:
        panel(dest, reps, ('ready', 'rest'), 208, min(3, len(reps)), 'ready-rest.png')
        panel(dest, reps, ('rest', 'press', 'action', 'rest_again', 'step', 'moving'), 152, 1, 'handoffs.png')
        for row in reps:
            if row['sequence']:
                motion(dest, row)
            else:
                errors.append(row['key'] + ': missing family film')
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pack', type=Path, help='read-only staged game pack')
    parser.add_argument('--out', type=Path, default=ROOT / '.runtime/weapon-rest')
    parser.add_argument('--only', nargs='+', metavar='ID_OR_FAMILY', help='diagnostic subset; default is the full catalog')
    parser.add_argument('--prior-ready', action='store_true', help='negative control on an explicitly supplied pre-rest pack')
    args = parser.parse_args()
    if args.prior_ready and not args.pack:
        parser.error('--prior-ready needs the pre-rest --pack')
    pack = args.pack.resolve(strict=True) if args.pack else None
    # HOME/APPDATA cover Unix and Windows. macOS resolves user:// via Cocoa;
    # do not start its autoloads until its profile redirection is supported.
    if os.sys.platform == 'darwin':
        parser.error('unsupported macOS profile isolation; use Linux or Windows')
    args.out.mkdir(parents=True, exist_ok=True)
    dest = Path(tempfile.mkdtemp(prefix='take-', dir=args.out.resolve()))
    print(dest, flush=True)
    start = time.monotonic()
    with tempfile.TemporaryDirectory(prefix='hearthstead-rest-') as tmp:
        sandbox = Path(tmp).resolve()
        for name in DRIVERS:
            shutil.copyfile(ROOT / 'tools' / name, sandbox / name)
        engine = engine_path()
        engine = shutil.which(engine) or str(Path(engine).resolve(strict=True))
        cmd = [engine, '--path', str(sandbox if pack else ROOT), '--fixed-fps', '30', '--windowed',
               '--resolution', '576x576', '--disable-vsync', '--audio-driver', 'Dummy']
        if pack:
            cmd += ['--main-pack', str(pack)]
        cmd += ['--script', str(sandbox / DRIVERS[0]), '--', '--no-mouse-capture']
        env = dict(os.environ)
        env.update({k: str(sandbox) for k in ('APPDATA', 'LOCALAPPDATA', 'HOME', 'USERPROFILE',
                                              'XDG_DATA_HOME', 'XDG_CONFIG_HOME', 'XDG_CACHE_HOME')})
        env.update(REST_PROFILE=str(sandbox), REST_ONLY=','.join(args.only or []), REST_PRIOR=str(int(args.prior_ready)),
                   REST_OUT=str(dest), IRONWOOD_MOUSE_CAPTURE='0')
        source = {'cmd': cmd, 'pack_sha256': digest(pack) if pack else None,
                  'driver_sha256': {name: digest(sandbox / name) for name in DRIVERS}}
        (dest / 'source.json').write_text(json.dumps(source, indent=2), encoding='utf-8')
        with (dest / 'godot.log').open('wb') as stream:
            try:
                run = subprocess.run(cmd, env=env, cwd=sandbox, stdout=stream, stderr=subprocess.STDOUT, timeout=300)
            except subprocess.TimeoutExpired:
                raise SystemExit(f'Rehearsal exceeded five minutes. See {dest / "godot.log"}')
    log = (dest / 'godot.log').read_text(encoding='utf-8', errors='replace')
    if run.returncode or 'REST_CAPTURED ' not in log or not (dest / 'receipt.json').is_file():
        raise SystemExit(f'Incomplete rehearsal; see {dest}\n{log[-3000:]}')
    report = json.loads((dest / 'receipt.json').read_text(encoding='utf-8'))
    errors = inspect(dest, report, args.only, args.prior_ready)
    if 'ERROR:' in log:
        errors.append('engine errors: inspect godot.log')
    gate = {'ok': not errors, 'scope': 'selection' if args.only else 'catalog', 'prior_control': args.prior_ready,
            'kits': len(report['takes']), 'wall_seconds': round(time.monotonic() - start, 2), 'errors': errors}
    (dest / 'gate.json').write_text(json.dumps(gate, indent=2), encoding='utf-8')
    print(json.dumps(gate, indent=2))
    return int(bool(errors))


if __name__ == '__main__':
    raise SystemExit(main())
