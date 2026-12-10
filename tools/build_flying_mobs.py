"""Build original flying enemies with the installed Blender 5.1 toolchain."""
from pathlib import Path
import argparse
import os
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
SPECIES = ("cursed_grimoire", "screech_bat")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mob", choices=(*SPECIES, "all"), default="all", nargs="?")
    parser.add_argument("--no-captures", action="store_true")
    parser.add_argument("--captures-only", action="store_true")
    args = parser.parse_args()
    blender = Path(os.environ.get("IRONWOOD_BLENDER", "C:/Program Files/Blender Foundation/Blender 5.1/blender.exe"))
    if not blender.is_file():
        parser.error("Blender is unavailable; set IRONWOOD_BLENDER to Blender 5.1.")
    for mob in SPECIES if args.mob == "all" else (args.mob,):
        command = [str(blender), "--background", "--python-exit-code", "1", "--python", str(ROOT / "tools/prepare_flying_mobs.py"), "--", mob]
        if args.no_captures: command.append("--no-captures")
        if args.captures_only: command.append("--captures-only")
        subprocess.run(command, cwd=ROOT, check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
