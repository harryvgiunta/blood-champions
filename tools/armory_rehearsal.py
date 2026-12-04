"""Rehearse all registered weapons, both mercenary height extremes and ranked clones.

python tools/armory_rehearsal.py                         # rendered three-phase proof
python tools/armory_rehearsal.py --metrics-only          # same physical gate, no display
python tools/armory_rehearsal.py --out .runtime/armory --movie
Requires the imported project. Output goes in a fresh take directory, even on failure.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

from run_tests import ROOT, engine_path


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--out', type=Path, default=ROOT / '.runtime/armory')
    parser.add_argument('--probe', default='', help='diagnostics only: isolate one ID, action or clone rank')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--metrics-only', action='store_true', help='headless; retain JSON evidence')
    mode.add_argument('--movie', action='store_true', help='also write a Godot MJPEG AVI of the complete run')
    args = parser.parse_args()
    dest = args.out.expanduser().resolve()
    dest.mkdir(exist_ok=True, parents=True)
    out = Path(tempfile.mkdtemp(prefix='take-', dir=dest))
    print(out, flush=True)
    exe = Path(engine_path()).expanduser().resolve()
    if exe.name.endswith('_console.exe'):
        renderer = exe.with_name(exe.name.removesuffix('_console.exe') + '.exe')
        if renderer.is_file():
            exe = renderer
    cmd = [str(exe), '--path', str(ROOT), '--fixed-fps', '60', '--resolution', '960x480', '--disable-vsync']
    cmd += ['--headless'] if args.metrics_only else ['--windowed']
    if args.movie:
        cmd += ['--write-movie', str(out / 'armory.avi')]
    cmd += ['--script', 'res://tools/armory_rehearsal.gd', '--', '--no-mouse-capture']
    with tempfile.TemporaryDirectory(prefix='armory-profile-') as sandbox:
        env = dict(os.environ, APPDATA=sandbox, LOCALAPPDATA=sandbox, HOME=sandbox,
                   XDG_DATA_HOME=sandbox, XDG_CONFIG_HOME=sandbox, XDG_CACHE_HOME=sandbox,
                   IRONWOOD_MOUSE_CAPTURE='0', ARMORY_PROFILE=sandbox, ARMORY_OUT=str(out), ARMORY_PROBE=args.probe)
        log = out / 'godot.log'
        with log.open('wb') as stream:
            run = subprocess.run(cmd, cwd=ROOT, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=1800)
        text = log.read_text(encoding='utf-8', errors='replace')
        marker = 'ARMORY_PROBE_OK ' if args.probe else 'ARMORY_OK '
        if run.returncode or 'ERROR:' in text or marker not in text:
            raise SystemExit(f'Armory failed. Inspect {out} (manifest.json and godot.log).\n{text[-4000:]}')
    report = json.loads((out / 'manifest.json').read_text(encoding='utf-8'))
    print(f"{report['scope']}: {len(report['takes'])} takes. {out}")


if __name__ == '__main__':
    main()
