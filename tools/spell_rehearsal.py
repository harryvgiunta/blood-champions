"""Rehearse live spells on a real display. Needs an imported project, Godot and Pillow.

python tools/spell_rehearsal.py
python tools/spell_rehearsal.py --ids fireball,fire_ray --views three_quarter --movie
python tools/spell_rehearsal.py --energy-review --project .runtime/ability-energy/baseline --out .runtime/ability-energy/before
python tools/spell_rehearsal.py --energy-review --out .runtime/ability-energy/after
python tools/spell_rehearsal.py --sheet-only .runtime/spell_rehearsal/<take>

Each run gets a new output subdirectory, with raw PNGs, manifest.json (draw index,
physics ticks from the press and actual gameplay events), sheets and optional AVI.
"""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import struct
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


def index_energy_movie(folder, manifest):
    """Resolve SceneTree draws against the encoded cut from black, not wall time.

    Godot's MJPEG writer emits a RIFF avih header and interleaved JPEG/PCM
    chunks in movi. Only inspect the lead-in; don't transcode the take.
    """
    from PIL import Image

    with (folder / "rehearsal.avi").open("rb") as movie:
        header = movie.read(4096)
        if header[:4] != b"RIFF" or header[8:12] != b"AVI ":
            raise ValueError("Expected Godot MJPEG AVI")
        fields = struct.unpack_from("<14I", header, header.index(b"avih") + 8)
        frames, width, height = fields[4], fields[8], fields[9]
        movie.seek(header.index(b"movi") + 4)
        black = draw = 0
        while draw < min(120, frames):
            tag, size = struct.unpack("<4sI", movie.read(8))
            if tag not in (b"00db", b"00dc"):
                movie.seek(size + (size & 1), 1)
                continue
            jpeg = movie.read(size)
            with Image.open(io.BytesIO(jpeg)) as image:
                light = image.convert("L").getextrema()[1]
            if light > 12 and black >= 3:
                break
            black = black + 1 if light <= 12 else 0
            draw += 1
            movie.seek(size & 1, 1)
        else:
            raise ValueError(f"No encoded cut from black in {folder}")

    [row] = manifest["takes"]
    offset = draw - row["start_draw"]
    for obj in [row, row["outcome"], *row["events"], *row["samples"], *row["outcome"]["paid_ticks"]]:
        for key in obj:
            if key == "draw" or key.endswith("_draw"):
                obj[key] += offset
    if not (0 <= row["start_draw"] <= row["press_draw"] - 30 and row["press_draw"] <= row["action_end_draw"]
            and row["action_end_draw"] + 30 <= row["end_draw"] < frames):
        raise ValueError(f"Invalid encoded take bounds in {folder}")
    manifest.update(movie_resolution=[width, height], movie_frames=frames, draw_offset=offset)
    (folder / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")


def main():
    arg = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    env = os.environ.copy()
    prefix = "IRONWOOD_REHEARSAL_"
    arg.add_argument("--ids", default=env.get(prefix + "IDS", ""), help="comma-separated ability IDs (default: all)")
    arg.add_argument("--views", default=env.get(prefix + "VIEWS", "three_quarter,shoulder"),
                     help="three_quarter, shoulder, or motion (fixed full-body lens, no skill ink; records joint travel)")
    arg.add_argument("--biome", choices=["arena", "wilderness", "caves"], default=env.get(prefix + "BIOME", "arena"),
                     help="shipped biome lighting and terrain for the live take")
    arg.add_argument("--out", type=Path, default=Path(env.get(prefix + "OUT") or ROOT / ".runtime/spell_rehearsal"),
                     help="parent for new take folder")
    game = arg.add_mutually_exclusive_group()
    game.add_argument("--pack", type=Path, help="rehearse an exported PCK in isolation instead of the working game")
    game.add_argument("--project", type=Path, help="imported runtime project; director always comes from this launcher")
    arg.add_argument("--energy-review", action="store_true", help="clean fixed-lens outcome review, one AVI/manifest per ID")
    arg.add_argument("--size", default="960x540")
    arg.add_argument("--ui", action="store_true", default=env.get(prefix + "UI") == "1", help="burn in ID and view")
    arg.add_argument("--movie", action="store_true", help="also record picture and live SFX with Godot Movie Maker (MJPEG AVI; select a few skills)")
    arg.add_argument("--no-sheets", action="store_true", help="skip sheet layout (energy movie indexing still needs Pillow)")
    arg.add_argument("--sheet-only", type=Path, help="remake sheets in a completed take folder; no engine")
    args = arg.parse_args()
    if args.sheet_only:
        sheets(args.sheet_only)
        return
    dest = args.out.expanduser().resolve()
    dest.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix="take-", dir=dest))
    runtime = (args.project or ROOT).expanduser().resolve(strict=True)
    if not args.pack and not (runtime / "project.godot").is_file():
        arg.error(f"Not an imported Godot project: {runtime}")
    # Freeze the director once for the entire pass, not once per engine launch.
    director = (Path(__file__).resolve().parent / "spell_rehearsal.gd").read_bytes()
    if args.energy_review:
        if args.ui:
            arg.error("Energy review requires a clean picture (no --ui)")
        args.views, args.movie = "energy", True
        ids = [s.strip() for s in args.ids.split(",")] if args.ids else ["greatsword_overhead"]
        if len(ids) != len(set(ids)) or any(not s.isidentifier() or not s.isascii() for s in ids):
            arg.error("Expected unique comma-separated IDs")
        # Discover the catalog from the *selected runtime* in the first take.
        # Each AVI has its own zero-based draw clock and stays below AVI size limits.
        for n, skill in enumerate(ids):
            folder = out / skill
            folder.mkdir()
            capture(args, env.copy(), prefix, runtime, director, folder, skill)
            manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
            index_energy_movie(folder, manifest)
            [row] = manifest["takes"]
            if row["id"] != skill or not row["outcome"]["verified"] or not (folder / "rehearsal.avi").stat().st_size:
                raise SystemExit(f"Incomplete take: {folder}")
            if n == 0 and not args.ids:
                catalog = manifest["catalog"]
                if len(set(catalog)) != len(catalog) or skill not in catalog or 'charge' in catalog:
                    raise SystemExit(f"Expected distinct playable review IDs, got {catalog}")
                ids.extend(s for s in catalog if s != skill)
        print(f"Completed {len(ids)} energy take(s): {out}")
    else:
        capture(args, env, prefix, runtime, director, out, args.ids)


def capture(args, env, prefix, runtime, director, out, ids):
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
        env.update({prefix + "PROFILE": tmp, prefix + "OUT": str(out), prefix + "IDS": ids,
                    prefix + "VIEWS": args.views, prefix + "UI": str(int(args.ui)),
                    prefix + "ENERGY": str(int(args.energy_review)), prefix + "BIOME": args.biome})
        project = Path(tmp) if pack else runtime
        # Load the identical external driver on both sides. No working-tree
        # assets, game scripts, or save data can leak into a packaged take.
        driver = Path(tmp) / "spell_rehearsal.gd"
        driver.write_bytes(director)
        (driver.parent / "proc_rehearsal.gd").write_bytes((ROOT / "tools/proc_rehearsal.gd").read_bytes())
        cmd = [str(binary.resolve()), "--path", str(project), "--windowed", "--resolution", args.size,
               "--fixed-fps", "60", "--disable-vsync"]
        if pack:
            cmd += ["--main-pack", str(pack)]
        cmd += ["--script", str(driver)]
        driver_hash = hashlib.sha256(director + (driver.parent / "proc_rehearsal.gd").read_bytes()).hexdigest()
        source = {"driver_sha256": driver_hash, "pack": str(pack) if pack else None,
                  "project": None if pack else str(runtime), "ids": ids, "energy_review": args.energy_review, "biome": args.biome}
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
