"""Portrait, three-quarter and rear studies of actual shipped warband profiles.

python tools/groom_lookbook.py
python tools/groom_lookbook.py --pack .runtime/motion-baseline/base.pck
python tools/groom_lookbook.py --all-fits --compare .runtime/groom/take-OLD

No writes to the game profile. Full-resolution PNGs, identity manifest, sheets
and log in a fresh take directory. --compare pairs identical IDs/views only.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from PIL import Image, ImageDraw
from run_tests import ROOT, engine_path


def sheets(out, manifest, comparison):
    previous = {}
    if comparison:
        before = json.loads((comparison / 'manifest.json').read_text(encoding='utf-8'))
        if before.get('fixture_sha256') != manifest['fixture_sha256']:
            raise ValueError('Different capture fixture: recapture the baseline before comparing')
        previous = {r['id']: r for r in before['cases']}
    for row in manifest['cases']:
        ids = row['id']
        columns = ['front', 'three_quarter', 'rear']
        layers = [(out, row, 'current')]
        if ids in previous:
            before = previous[ids]
            if any(before[k] != row[k] for k in ('face', 'hair', 'beard', 'dye', 'skin')):
                raise ValueError(f'Profile mismatch on body {ids}: refuse to compare')
            layers.insert(0, (comparison, before, 'before'))
        board = Image.new('RGB', (3 * 448, len(layers) * 480), '#252a2e')
        draw = ImageDraw.Draw(board)
        for i, (folder, record, label) in enumerate(layers):
            y = i * 480
            draw.text((8, y + 8), f"{label}  #{ids}  {row['face']}  {row['hair'] or 'shaved'}  "
                      f"{row['beard']}  hair {row['dye']} / skin {row['skin']}", fill='white')
            for j, column in enumerate(columns):
                with Image.open(folder / record['views'][column]) as im:
                    if im.size != (448, 448):
                        raise ValueError(f'Unexpected view size for {ids}/{column}: {im.size}')
                    board.paste(im.convert('RGB'), (j * 448, y + 32))
        board.save(out / f'sheet_{ids:03}.jpg', quality=93)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--out', type=Path, default=ROOT / '.runtime/groom')
    p.add_argument('--pack', type=Path, help='use immutable export for both code and assets')
    p.add_argument('--all-fits', action='store_true', help='cover every face/beard pairing via real mercenary IDs')
    p.add_argument('--compare', type=Path, help='previous take with the same camera fixture')
    args = p.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(dir=args.out.resolve(), prefix='take-'))
    print(out, flush=True)
    with tempfile.TemporaryDirectory(prefix='blood-groom-profile-') as sandbox:
        env = dict(os.environ, APPDATA=sandbox, LOCALAPPDATA=sandbox, HOME=sandbox, XDG_DATA_HOME=sandbox,
                   XDG_CONFIG_HOME=sandbox, XDG_CACHE_HOME=sandbox, IRONWOOD_MOUSE_CAPTURE='0',
                   GROOM_PROFILE=sandbox, GROOM_OUT=str(out), GROOM_ALL_FITS=str(int(args.all_fits)))
        cmd = [engine_path(), '--windowed', '--resolution', '480x480', '--fixed-fps', '60', '--disable-vsync']
        if args.pack:
            pack = args.pack.resolve(strict=True)
            # The preserved pack has no verification script. Keep the external
            # entrypoint outside res://; every preload still resolves in the pack.
            script = shutil.copy(ROOT / 'tools/groom_lookbook.gd', sandbox)
            cmd += ['--main-pack', str(pack), '--script', script]
        else:
            cmd += ['--path', str(ROOT), '--script', 'res://tools/groom_lookbook.gd']
        log = out / 'godot.log'
        with log.open('wb') as sink:
            run = subprocess.run(cmd + ['--', '--no-mouse-capture'], env=env, cwd=sandbox,
                                 stdout=sink, stderr=subprocess.STDOUT, timeout=240)
        text = log.read_text(encoding='utf-8', errors='replace')
        if run.returncode or 'GROOM_LOOKBOOK ' not in text or 'ERROR:' in text:
            raise SystemExit(f'Capture failed. {log}\n{text[-3000:]}')
    path = out / 'manifest.json'
    manifest = json.loads(path.read_text(encoding='utf-8'))
    manifest['source'] = str(pack) if args.pack else 'imported project'
    if args.pack:
        with pack.open('rb') as f:
            manifest['pack_sha256'] = hashlib.file_digest(f, 'sha256').hexdigest()
    manifest['fixture_sha256'] = hashlib.sha256((ROOT / 'tools/groom_lookbook.gd').read_bytes()).hexdigest()
    path.write_text(json.dumps(manifest, indent=2), encoding='utf-8')
    sheets(out, manifest, args.compare)
    print(f"{len(manifest['cases'])} profiles; inspect the PNGs and sheets in {out}")


if __name__ == '__main__':
    main()
