"""Record bounded historical spell batches with the shipped live rehearsal.

The driver is external; game scripts/assets always come from the selected
project or PCK. Real-window captures share the historical renderer lock.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile

from capture_guard import ROOT, run_renderer


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--project", type=Path)
    source.add_argument("--pack", type=Path)
    parser.add_argument("--profile", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--ids", default="")
    parser.add_argument("--view", choices=["three_quarter", "shoulder"], default="three_quarter")
    parser.add_argument("--batch-size", type=int, default=6)
    parser.add_argument("--timeout", type=float, default=150.0)
    args = parser.parse_args()
    if not 1 <= args.batch_size <= 8:
        parser.error("Use 1–8 cases per renderer lifetime")
    catalog = json.loads((ROOT / ".runtime/attack-history-review/work/player_catalog.json").read_text(encoding="utf-8"))
    available = {row["capture_id"] for row in catalog["entries"] if row["capture_kind"] == "player_ability"}
    ids = args.ids.split(",") if args.ids else sorted(available)
    if len(ids) != len(set(ids)) or any(key not in available for key in ids):
        raise ValueError("Unknown or repeated ability IDs")
    sys.path.insert(0, str(ROOT / "tools"))
    from run_tests import engine_path
    binary = str(Path(engine_path()).resolve())
    driver_bytes = (ROOT / "tools/spell_rehearsal.gd").read_bytes()
    rehearsal_bytes = (ROOT / "tools/proc_rehearsal.gd").read_bytes()
    wrapper = '''extends @BASE@
func _initialize() -> void:
	super._initialize()
	call_deferred("_capture_pacing")
func _capture_pacing() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	print("HISTORY_CAPTURE_READY focused=", DisplayServer.window_is_focused())
'''
    driver_hash = hashlib.sha256(driver_bytes + rehearsal_bytes + wrapper.encode()).hexdigest()
    output = args.out.resolve()
    output.mkdir(parents=True, exist_ok=True)
    project = args.project.resolve(strict=True) if args.project else None
    pack = args.pack.resolve(strict=True) if args.pack else None
    pack_hash = None
    if pack:
        with pack.open("rb") as stream:
            pack_hash = hashlib.file_digest(stream, "sha256").hexdigest()
    for number, start in enumerate(range(0, len(ids), args.batch_size), 1):
        chosen = ids[start:start + args.batch_size]
        folder = output / f"batch-{number:03d}"
        if folder.exists() and any(folder.iterdir()):
            manifest = folder / "manifest.json"
            log = folder / "godot.log"
            stamp = folder / "source.json"
            if manifest.is_file() and log.is_file() and stamp.is_file():
                saved = json.loads(stamp.read_text(encoding="utf-8"))
                report = json.loads(manifest.read_text(encoding="utf-8"))
                text = log.read_text(encoding="utf-8", errors="replace")
                if (saved.get("ids") == ",".join(chosen) and saved.get("profile") == args.profile
                        and saved.get("driver_sha256") == driver_hash
                        and {row["id"] for row in report["takes"]} == set(chosen)
                        and "REHEARSAL_OK " in text and "ERROR:" not in text):
                    print(f"SPELL_CAPTURE_REUSE batch={number} ids={','.join(chosen)}", flush=True)
                    continue
            raise ValueError(f"Refusing to overwrite an incomplete recording: {folder}")
        folder.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="blood-history-spells-") as profile:
            sandbox = Path(profile)
            base = sandbox / "spell_rehearsal_base.gd"
            base.write_bytes(driver_bytes)
            (sandbox / "proc_rehearsal.gd").write_bytes(rehearsal_bytes)
            driver = sandbox / "spell_rehearsal.gd"
            driver.write_text(wrapper.replace("@BASE@", json.dumps(base.as_posix())), encoding="utf-8")
            env = os.environ.copy()
            env.update({key: profile for key in ["APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "HOME"]})
            env.update(IRONWOOD_MOUSE_CAPTURE="0", IRONWOOD_REHEARSAL_PROFILE=profile,
                       IRONWOOD_REHEARSAL_OUT=str(folder), IRONWOOD_REHEARSAL_IDS=",".join(chosen),
                       IRONWOOD_REHEARSAL_VIEWS=args.view, IRONWOOD_REHEARSAL_UI="1",
                       IRONWOOD_REHEARSAL_ENERGY="0", IRONWOOD_REHEARSAL_BIOME="arena")
            source_stamp = {"profile": args.profile, "project": str(project) if project else None,
                            "pack": str(pack) if pack else None, "pck_sha256": pack_hash,
                            "ids": ",".join(chosen), "driver_sha256": driver_hash,
                            "base_driver_sha256": hashlib.sha256(driver_bytes).hexdigest(),
                            "capture_flags": {"foreground": False, "position": "top_right", "always_on_top": False,
                                              "vsync": "disabled", "max_fps": 0},
                            "capture_mode": "performed_gameplay", "energy_review": False}
            (folder / "source.json").write_text(json.dumps(source_stamp, indent=2) + "\n", encoding="utf-8")
            command = [binary, "--path", str(project or sandbox), "--windowed", "--resolution", "1280x800",
                       "--fixed-fps", "60", "--disable-vsync", "--audio-driver", "Dummy"]
            if pack:
                command += ["--main-pack", str(pack)]
            command += ["--script", str(driver), "--write-movie", str(folder / "rehearsal.avi")]
            with (folder / "godot.log").open("wb") as log:
                result = run_renderer(command, env=env, log=log, cwd=project or sandbox, timeout=args.timeout)
            text = (folder / "godot.log").read_text(encoding="utf-8", errors="replace")
            if result.returncode or "REHEARSAL_OK " not in text or "ERROR:" in text:
                raise RuntimeError(f"Historical spell recording failed: {folder / 'godot.log'}")
            report = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
            if {row["id"] for row in report["takes"]} != set(chosen):
                raise ValueError(f"Historical spell recording omitted a requested case: {folder}")
        print(f"SPELL_CAPTURE_DONE batch={number} ids={','.join(chosen)} out={folder}", flush=True)


if __name__ == "__main__":
    main()
