"""Film the reported grip in Hearthstead, without opening the user's save.

python tools/town_grip_camera.py --pack .runtime/motion-baseline/base.pck --record-defects
python tools/town_grip_camera.py                     # identical camera, current project
python tools/town_grip_camera.py --families --heights min max   # opt-in transition coverage
Use tools/armory_rehearsal.py separately for the projectile/damage and clone matrix.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from run_tests import ROOT, engine_path


def comparison(before, after, motion):
    """Compare like-for-like images; no flipping, pose registration, or cropping."""
    from PIL import Image, ImageDraw

    def panel(paths, labels):
        with Image.open(paths[0]) as first:
            width, height = first.size
        sheet = Image.new('RGB', (width * len(paths), height + 24), '#141414')
        draw = ImageDraw.Draw(sheet)
        for i, (path, label) in enumerate(zip(paths, labels, strict=True)):
            with Image.open(path) as image:
                if image.size != (width, height):
                    raise ValueError(f'Different resolution at {path}')
                sheet.paste(image, (i * width, 24))
            draw.text((i * width + 8, 5), label, fill='white')
        return sheet

    old = json.loads((before / 'source.json').read_text())
    new = json.loads((after / 'source.json').read_text())
    if not old.get('pck_sha256') or any(old.get(key) != new.get(key) for key in ('driver_sha256', 'skin_probe_sha256')):
        raise ValueError('Comparison needs the prior pack and identical capture driver')
    stem = 'reported-sword_great'
    for side in ('owner', 'guest'):
        for view in ('reported', 'front', 'top', 'left', 'right'):
            frame = f'{stem}-{side}-idle-{view}.png'
            panel([before / frame, after / frame], [f'Before / {side} / {view}', f'After / {side} / {view}']).save(
                after / f'compare-{side}-idle-{view}.png')
        if motion:
            pattern = f'{stem}-{side}-sequence-*.png'
            frames = sorted(after.glob(pattern))
            if not frames or [p.name for p in frames] != sorted(p.name for p in before.glob(pattern)):
                raise ValueError('Comparison needs matching --motion sequences (both takes)')
            images = []
            for frame in frames:
                image = panel([before / frame.name, frame], [f'Before / {side}', f'After / {side}'])
                image.thumbnail((960, 520), Image.Resampling.LANCZOS)
                images.append(image)
            images[0].save(after / f'compare-{side}-motion.webp', save_all=True,
                           append_images=images[1:], duration=50, loop=0, quality=82, method=2)


def skin_report(dest):
    """Keep pad penetration, inter-arm piercing and soft-skin stretch distinct."""
    summary = {}
    with (dest / 'frames.jsonl').open(encoding='utf-8') as stream:
        for line in stream:
            f = json.loads(line)
            if 'skin' not in f:
                continue
            key = f"{f['kit']}/{f['beat']}/{'guest' if f['role'] else 'owner'}"
            row = summary.setdefault(key, {'skin_samples': 0, 'piercing_samples': 0,
                                           'grip_defects': 0, 'worst_tip_edge_p99': 0})
            row['skin_samples'] += 1
            skin = f['skin']
            row['piercing_samples'] += int(any(skin['piercing_tris_lr']))
            row['worst_tip_edge_p99'] = max(row['worst_tip_edge_p99'], skin['fingertip_edge_ratio_p99'])
            # Half a handle radius of piercing, or no pad at all within that
            # distance, isn't a seated fingertip. Windup can release a hand.
            if f['kit'].endswith('-sword_great') and f['beat'] in ('idle', 'jog', 'walk', 'guard') and f['frame'] >= 6:
                gaps = skin['digit_leather_min_signed_m']
                if len(gaps) != 10 or any(abs(gap) > 0.014 for gap in gaps.values()):
                    row.setdefault('first_grip_defect', {'tick': f['tick'], 'signed_pad_m': gaps})
                    row['grip_defects'] += 1
    (dest / 'skin-summary.json').write_text(json.dumps(summary, indent=2))
    return bool(summary) and not any(r['grip_defects'] for r in summary.values())


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--pack', type=Path, help='read-only exported PCK instead of the live project')
    p.add_argument('--out', type=Path, default=ROOT / '.runtime/town-grip')
    p.add_argument('--kit', default='', help='one family for diagnostics (e.g. bow_short); includes its ability')
    p.add_argument('--families', action='store_true', help='all family transitions, instead of the reported greatsword')
    p.add_argument('--heights', nargs='+', default=['reported'], help='reported, min, max, or specific roster heights (0.86 to 1.14 in steps of .01)')
    p.add_argument('--motion', action='store_true', help='retain every third frame on both seats (20 fps)')
    p.add_argument('--record-defects', action='store_true', help='record a known bad before; do not fail on a measured defect')
    p.add_argument('--compare', type=Path, help='prior --record-defects PCK take for same-camera PNGs and optional 20 fps comparison')
    args = p.parse_args()
    scales = {f'{n / 100:.2f}' for n in range(86, 115)}
    if set(args.heights) - scales - {'reported', 'min', 'max'}:
        p.error('invalid --heights (use two decimals for numeric roster heights)')
    if args.compare and ('reported' not in args.heights or args.kit not in ('', 'sword_great')):
        p.error('--compare requires the reported-height sword_great take')
    args.out.mkdir(exist_ok=True, parents=True)
    dest = Path(tempfile.mkdtemp(prefix='take-', dir=args.out.resolve()))
    pack = args.pack.resolve(strict=True) if args.pack else None
    print(dest, flush=True)
    with tempfile.TemporaryDirectory(prefix='hearthstead-grip-') as tmp:
        # External path (outside both the working project and pack). No source-game
        # fallbacks when inspecting an export: cwd and --path are the empty sandbox.
        driver = Path(shutil.copy(ROOT / 'tools/town_grip_camera.gd', tmp))
        skin = Path(shutil.copy(ROOT / 'tools/town_grip_skin.gd', tmp))
        shutil.copy(ROOT / 'tools/proc_rehearsal.gd', tmp)
        cmd = [engine_path(), '--path', tmp if pack else str(ROOT), '--fixed-fps', '60', '--windowed',
               '--resolution', '864x864', '--disable-vsync', '--audio-driver', 'Dummy']
        if pack:
            cmd += ['--main-pack', str(pack)]
        cmd += ['--script', str(driver), '--', '--no-mouse-capture']
        env = dict(os.environ, APPDATA=tmp, LOCALAPPDATA=tmp, HOME=tmp, XDG_DATA_HOME=tmp,
                   XDG_CONFIG_HOME=tmp, XDG_CACHE_HOME=tmp, GRIP_PROFILE=tmp, GRIP_OUT=str(dest),
                   GRIP_HEIGHTS=','.join(args.heights), GRIP_FAMILIES=str(int(args.families)),
                   GRIP_MOTION=str(int(args.motion)), GRIP_RECORD_DEFECTS=str(int(args.record_defects)), IRONWOOD_MOUSE_CAPTURE='0')
        env['GRIP_FOCUS'] = args.kit
        source = {'pack': str(pack) if pack else None, 'engine': str(cmd[0]), 'driver_sha256': hashlib.sha256(driver.read_bytes()).hexdigest()}
        source['skin_probe_sha256'] = hashlib.sha256(skin.read_bytes()).hexdigest()
        if not pack:
            # Source trees can change between runs; pin the pose consumer and
            # worn assets too, not just the script which measured them.
            paths = ('scripts/archer.gd', 'scripts/sword.gd', 'scripts/warband/warband_body.gd',
                     'assets/characters/armor/ironwood_naked.glb', 'assets/characters/warband/ironwood_hair.glb')
            source['working_files_sha256'] = {path: hashlib.sha256((ROOT / path).read_bytes()).hexdigest() for path in paths}
        if pack:
            with pack.open('rb') as src:
                source['pck_sha256'] = hashlib.file_digest(src, 'sha256').hexdigest()
        (dest / 'source.json').write_text(json.dumps(source, indent=2))
        with (dest / 'godot.log').open('wb') as stream:
            ret = subprocess.run(cmd, cwd=tmp, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=1800)
        log = (dest / 'godot.log').read_text(encoding='utf-8', errors='replace')
        # Keep comparative evidence even if a physical/asset gate is red;
        # still propagate the error after writing it. A failed boot isn't a take.
        complete = 'GRIP_CAPTURED' in log and (dest / 'defects.json').is_file()
        grip_ok = complete and skin_report(dest)
        if complete and args.compare:
            comparison(args.compare, dest, args.motion)
        if ret.returncode or 'ERROR:' in log or not complete or (not grip_ok and not args.record_defects):
            raise SystemExit(f'{dest}\n{log[-5000:]}')


if __name__ == '__main__':
    main()
