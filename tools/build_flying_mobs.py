"""Build original flying enemies with the installed Blender 5.1 toolchain."""
from pathlib import Path
import argparse
import os
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
SPECIES = ("cursed_grimoire", "screech_bat")

# Bind-space contact points of the two rump locks that ground the final
# death pose. Shared by Blender's skin clearance bake and the groom, in
# glTF metres, so replacing the locks doesn't alter the pelvis track.
BAT_RUMP = ((-.024320137, .290156037, .151144654), (.014731624, .250947356, .151841745))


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
        if mob == "screech_bat" and not args.captures_only:
            subprocess.run([sys.executable, "tools/mob_groom.py", mob], cwd=ROOT, check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
