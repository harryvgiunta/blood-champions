"""Render all thirty stages and the Blood Pit through the shipped game.

python tools/arena_lookbook.py
Requires an imported project, Pillow and a real display. Each take has a new
folder and a temporary profile; nothing is read from a player's saves.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from PIL import Image, ImageDraw
from run_tests import ROOT, engine_path


def sheet(out, name, shots, columns=2):
    board = Image.new('RGB', (columns * 480, ((len(shots) + columns - 1) // columns) * 326), '#161a1c')
    draw = ImageDraw.Draw(board)
    for i, shot in enumerate(shots):
        x, y = (i % columns) * 480, (i // columns) * 326
        draw.text((x + 8, y + 6), shot.replace('_', ' '), fill='white')
        with Image.open(out / (shot + '.png')) as frame:
            frame.thumbnail((480, 300), Image.Resampling.LANCZOS)
            board.paste(frame.convert('RGB'), (x, y + 26))
    board.save(out / (name + '.jpg'), quality=94)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=ROOT / '.runtime/arena-lookbook')
    parser.add_argument('--project', type=Path, default=ROOT, help='imported checkout or clean runtime tree')
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(dir=args.out.resolve(), prefix='take-'))
    print(out, flush=True)
    with tempfile.TemporaryDirectory(prefix='arena-profile-') as sandbox:
        env = {**os.environ, **dict.fromkeys(('APPDATA', 'LOCALAPPDATA', 'HOME', 'XDG_DATA_HOME',
                                              'XDG_CONFIG_HOME', 'XDG_CACHE_HOME'), sandbox),
               'ARENA_PROFILE': sandbox, 'ARENA_OUT': str(out), 'IRONWOOD_MOUSE_CAPTURE': '0'}
        engine = Path(engine_path()).resolve()
        if engine.name.endswith('_console.exe'):
            binary = engine.with_name(engine.name.removesuffix('_console.exe') + '.exe')
            if binary.is_file():
                engine = binary
        driver = shutil.copy(ROOT / 'tools/arena_lookbook.gd', sandbox)
        command = [str(engine), '--path', str(args.project.resolve()), '--windowed', '--resolution',
                   '1152x720', '--disable-vsync', '--audio-driver', 'Dummy', '--fixed-fps', '60',
                   '--script', driver, '--', '--no-mouse-capture']
        log = out / 'godot.log'
        with log.open('wb') as stream:
            run = subprocess.run(command, cwd=sandbox, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=120)
        text = log.read_text(encoding='utf-8', errors='replace')
        if run.returncode or 'ERROR:' in text or 'ARENA_LOOKBOOK sets=12' not in text:
            errors = [line for line in text.splitlines() if 'ERROR:' in line]
            raise SystemExit(f'Lookbook failed. {log}\n' + ('\n'.join(errors[:12]) or text[-1500:]))
    rows = [json.loads(line.removeprefix('ARENA_PLATE ')) for line in text.splitlines() if line.startswith('ARENA_PLATE ')]
    if [r['level'] for r in rows[:-1]] != list(range(1, 31)) or rows[-1]['biome'] != 'arena':
        raise SystemExit('Incomplete level tour')
    (out / 'manifest.json').write_text(json.dumps(rows, indent=2), encoding='utf-8')
    for biome in ('wilderness', 'caves', 'sanctuary', 'arena'):
        entries = [r for r in rows if r['biome'] == biome]
        shapes = sorted({r['shape'] for r in entries})
        sheet(out, biome + '_play', [r['name'] + '_play' for r in entries])
        sheet(out, biome + '_detail', [s + '_' + view for s in shapes for view in ('ground', 'skyline')])
    print(f'{len(rows)} encounters; see the full frames, contact sheets and manifest in {out}')


if __name__ == '__main__':
    main()
