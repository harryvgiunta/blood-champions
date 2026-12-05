"""Rehearse live spells on a real display. Needs an imported project, Godot and Pillow.

python tools/spell_rehearsal.py
python tools/spell_rehearsal.py --ids fireball,fire_ray --views three_quarter --movie
python tools/spell_rehearsal.py --sheet-only .runtime/spell_rehearsal/<take>

Each run gets a new output subdirectory, with raw PNGs, manifest.json (draw index,
physics ticks from the press and actual gameplay events), sheets and optional AVI.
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


def sheets(out):
    from PIL import Image, ImageDraw, ImageOps

    takes = json.loads((out / "manifest.json").read_text(encoding="utf-8"))["takes"]
    for view in dict.fromkeys(take["view"] for take in takes):
        group = [take for take in takes if take["view"] == view]
        for start in range(0, len(group), 6):
            page = group[start:start + 6]
            w, h = 352, 198
            cols = max(len(take["samples"]) for take in page)
            board = Image.new("RGB", (cols * (w + 4), len(page) * (h + 29)), "#201f21")
            draw = ImageDraw.Draw(board)
            for j, take in enumerate(page):
                for i, sample in enumerate(take["samples"]):
                    x, y = i * (w + 4), j * (h + 29)
                    with Image.open(out / sample["png"]) as im:
                        thumb = ImageOps.contain(im.convert("RGB"), (w, h), Image.Resampling.LANCZOS)
                    board.paste(thumb, (x + (w - thumb.width) // 2, y))
                    draw.text((x + 5, y + h + 4), f'{take["id"]} / {sample["beat"]}'
                              f'   +{sample["physics_tick"]}t', fill="#f5dfb1")
            board.save(out / f"sheet_{view}_{start // 6 + 1:02d}.jpg", quality=92)


def main():
    arg = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    env = os.environ.copy()
    prefix = "IRONWOOD_REHEARSAL_"
    arg.add_argument("--ids", default=env.get(prefix + "IDS", ""), help="comma-separated ability IDs (default: all)")
    arg.add_argument("--views", default=env.get(prefix + "VIEWS", "three_quarter,shoulder"),
                     help="three_quarter, shoulder, or motion (fixed full-body lens, no skill ink; records joint travel)")
    arg.add_argument("--out", type=Path, default=Path(env.get(prefix + "OUT") or ROOT / ".runtime/spell_rehearsal"),
                     help="parent for new take folder")
    arg.add_argument("--pack", type=Path, help="rehearse an exported PCK in isolation instead of the working game")
    arg.add_argument("--size", default="960x540")
    arg.add_argument("--ui", action="store_true", default=env.get(prefix + "UI") == "1", help="burn in ID and view")
    arg.add_argument("--movie", action="store_true", help="also record picture and live SFX with Godot Movie Maker (MJPEG AVI; select a few skills)")
    arg.add_argument("--no-sheets", action="store_true", help="PNG/manifest only; does not need Pillow")
    arg.add_argument("--sheet-only", type=Path, help="remake sheets in a completed take folder; no engine")
    args = arg.parse_args()
    if args.sheet_only:
        sheets(args.sheet_only)
        return
    dest = args.out.expanduser().resolve()
    dest.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix="take-", dir=dest))
    binary = Path(engine_path()).expanduser()
    # The console forwarder may exit before its renderer child. Supervise the renderer itself.
    if binary.name.endswith("_console.exe"):
        gui = binary.with_name(binary.name.removesuffix("_console.exe") + ".exe")
        if gui.is_file():
            binary = gui
    print(f"Rehearsal: {out}", flush=True)
    pack = args.pack.expanduser().resolve(strict=True) if args.pack else None
    with tempfile.TemporaryDirectory(prefix="blood-spell-rehearsal-") as tmp:
        # Autoloads touch user:// *before* a SceneTree script gets its first frame.
        # Sandbox the entire process; redirecting only Warband.save_path is too late.
        env.update(APPDATA=tmp, LOCALAPPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
                   XDG_CACHE_HOME=tmp, HOME=tmp, IRONWOOD_MOUSE_CAPTURE="0")
        env.update({prefix + "PROFILE": tmp, prefix + "OUT": str(out), prefix + "IDS": args.ids,
                    prefix + "VIEWS": args.views, prefix + "UI": str(int(args.ui))})
        project = Path(tmp) if pack else ROOT
        # Load the identical external driver on both sides. No working-tree
        # assets, game scripts, or save data can leak into a packaged take.
        driver = Path(shutil.copy(ROOT / "tools/spell_rehearsal.gd", tmp))
        cmd = [str(binary.resolve()), "--path", str(project), "--windowed", "--resolution", args.size,
               "--fixed-fps", "60", "--disable-vsync"]
        if pack:
            cmd += ["--main-pack", str(pack)]
        cmd += ["--script", str(driver)]
        source = {"driver_sha256": hashlib.sha256(driver.read_bytes()).hexdigest(), "pack": str(pack) if pack else None}
        if pack:
            with pack.open("rb") as stream:
                source["pck_sha256"] = hashlib.file_digest(stream, "sha256").hexdigest()
        (out / "source.json").write_text(json.dumps(source, indent=2), encoding="utf-8")
        if args.movie:
            cmd += ["--write-movie", str(out / "rehearsal.avi")]
        cmd += ["--", "--no-mouse-capture"]
        log = out / "godot.log"
        try:
            with log.open("wb") as stream:
                run = subprocess.run(cmd, cwd=project, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=900)
        except subprocess.TimeoutExpired:
            raise SystemExit(f"Timed out rendering; inspect {log}")
        text = log.read_text(encoding="utf-8", errors="replace")
        if run.returncode or "REHEARSAL_OK " not in text or "ERROR:" in text:
            raise SystemExit(f"Rehearsal failed; inspect {log}\n{text[-6000:]}")
    if not args.no_sheets:
        sheets(out)
    print(f"Inspect {out / 'manifest.json'} and the raw PNGs.")


if __name__ == "__main__":
    main()
