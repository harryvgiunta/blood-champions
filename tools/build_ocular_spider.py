"""Build the original Ocular Spider and its lower-cost spiderling in Blender."""
from pathlib import Path
import argparse
import os
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
SPECIES = ('ocular_spider', 'ocular_spiderling')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('species', choices=(*SPECIES, 'all'), default='all', nargs='?')
    parser.add_argument('--no-captures', action='store_true')
    parser.add_argument('--captures-only', action='store_true')
    args = parser.parse_args()
    blender = Path(os.environ.get('IRONWOOD_BLENDER', 'C:/Program Files/Blender Foundation/Blender 5.1/blender.exe'))
    if not blender.is_file():
        parser.error('Set IRONWOOD_BLENDER to the installed Blender 5.1 executable.')
    for species in SPECIES if args.species == 'all' else (args.species,):
        command = [str(blender), '--background', '--python-exit-code', '1', '--python', str(ROOT / 'tools/prepare_ocular_spider.py'), '--', species]
        if args.no_captures: command.append('--no-captures')
        if args.captures_only: command.append('--captures-only')
        subprocess.run(command, cwd=ROOT, check=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
