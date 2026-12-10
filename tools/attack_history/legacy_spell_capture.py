"""Inspect/capture native historical equipped casts without modern rehearsal assumptions.

python tools/attack_history/legacy_spell_capture.py inspect --project .runtime/reference-original
python tools/attack_history/legacy_spell_capture.py capture --pack old.pck --archived-driver SNAPSHOT/tools/attack_history/legacy_spell_capture.gd --ids fireball
Use the capture driver preserved with the selected historical build. The current
tree does not emulate its gameplay APIs. Previously recorded artifacts need no driver.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from capture_guard import run_renderer
from player_catalog import ROOT, encoded_offset, load, relative, save


def execute(args):
    sys.path.insert(0, str(ROOT / "tools"))
    from run_tests import engine_path
    project = args.project.resolve(strict=True) if args.project else None
    pack = args.pack.resolve(strict=True) if args.pack else None
    if project is None and pack is None:
        raise SystemExit("Select --project or --pack explicitly; no current-game fallback")
    if project and not (project / "project.godot").is_file():
        raise SystemExit("Selected project has no project.godot")
    if project and project != ROOT:
        for directory in ("assets", "scripts", "shaders"):
            native = project / directory
            if native.exists() and not native.resolve().is_relative_to(project):
                raise SystemExit(f"Unreconstructable native snapshot: {native} resolves outside historical project to {native.resolve()}; current-bank substitution refused")
    ids = args.ids or os.environ.get("IRONWOOD_LEGACY_IDS", "")
    if ids and (len(ids.split(",")) != len(set(ids.split(","))) or any(not id.isidentifier() for id in ids.split(","))):
        raise SystemExit("Expected unique comma-separated source ability IDs")
    args.out.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix="legacy-" + args.command + "-", dir=args.out.resolve()))
    driver_path = args.archived_driver or (project / "tools/attack_history/legacy_spell_capture.gd" if project else None)
    if driver_path is None or not driver_path.is_file():
        raise SystemExit("Historical capture requires the archived build's native driver (--archived-driver); use recorded footage when no driver survives.")
    driver_bytes = driver_path.read_bytes()
    source = dict(schema=1, profile=args.profile, project=str(project) if project else None,
                  pack=str(pack) if pack else None, ids=ids, capture_mode="performed_historical_gameplay",
                  driver_sha256=hashlib.sha256(driver_bytes).hexdigest(),
                  driver="tools/attack_history/legacy_spell_capture.gd",
                  camera="selected runtime's native PossessionCamera", stage="selected runtime's native arena")
    if pack:
        with pack.open("rb") as stream:
            source["pck_sha256"] = hashlib.file_digest(stream, "sha256").hexdigest()
    else:
        source["script_hashes"] = {}
        for folder in ("scripts", "scripts/warband", "scripts/roguelite"):
            for path in (project / folder).glob("*.gd"):
                if path.name in ("ability_rules.gd", "ability_runner.gd", "ability_fx.gd", "ability_signatures.gd",
                                 "archer.gd", "spell_projectile.gd", "fire_ray.gd", "warband_body.gd",
                                 "warband_abilities.gd", "possession_camera.gd", "roguelite_stage.gd"):
                    source["script_hashes"][path.relative_to(project).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
        revision = project / "revision.txt"
        if revision.is_file():
            source["source_revision_stamp"] = revision.read_text(encoding="utf-8").strip()
        history = project / "history-source.json"
        if history.is_file():
            snapshot = load(history)
            source["native_snapshot"] = {key: snapshot.get(key) for key in ("key", "origin", "source_fingerprint", "recovered_evidence")}
        source["visual_resource_hashes"] = {}
        resources = [project / "assets/vfx/action_ink.res", project / "assets/vfx/cast_meshes.res",
                     project / "assets/characters/action_performances.res", project / "assets/characters/ironwood_ranger.glb"]
        for resource in resources:
            key = resource.relative_to(project).as_posix()
            if resource.is_file():
                with resource.open("rb") as stream:
                    source["visual_resource_hashes"][key] = hashlib.file_digest(stream, "sha256").hexdigest()
            else:
                source["visual_resource_hashes"][key] = "absent"
    save(out / "source.json", source)
    with tempfile.TemporaryDirectory(prefix="blood-legacy-spells-") as sandbox:
        temp = Path(sandbox)
        driver = temp / "legacy_spell_capture.gd"
        driver.write_bytes(driver_bytes)
        env = os.environ.copy()
        env.update(APPDATA=sandbox, LOCALAPPDATA=sandbox, XDG_DATA_HOME=sandbox, XDG_CONFIG_HOME=sandbox,
                   XDG_CACHE_HOME=sandbox, HOME=sandbox, IRONWOOD_MOUSE_CAPTURE="0",
                   IRONWOOD_LEGACY_PROFILE=sandbox, IRONWOOD_LEGACY_OUT=str(out), IRONWOOD_LEGACY_IDS=ids,
                   IRONWOOD_LEGACY_INSPECT="1" if args.command == "inspect" else "0")
        runtime = temp if pack else project
        command = [str(Path(args.engine or engine_path()).resolve()), "--path", str(runtime)]
        if pack:
            command += ["--main-pack", str(pack)]
        if args.command == "inspect":
            command += ["--headless"]
        else:
            command += ["--windowed", "--resolution", args.size, "--fixed-fps", "60", "--disable-vsync",
                        "--write-movie", str(out / "rehearsal.avi")]
        command += ["--script", str(driver), "--", "--no-mouse-capture"]
        with (out / "godot.log").open("wb") as log:
            result = run_renderer(command, env=env, log=log, cwd=runtime, timeout=args.timeout)
        text = (out / "godot.log").read_text(encoding="utf-8", errors="replace")
        marker = "LEGACY_INSPECT_OK" if args.command == "inspect" else "LEGACY_CAPTURE_OK"
        if result.returncode or marker not in text or "ERROR:" in text:
            raise SystemExit(f"Legacy {args.command} failed: {out / 'godot.log'}\n{text[-6000:]}")
    inspection = load(out / "inspection.json")
    dependencies = inspection["modern_fixture_dependencies"]
    print(json.dumps(dict(profile=args.profile, catalog_count=len(inspection["catalog"]),
                          modern_fixture_dependencies=dependencies, output=relative(out))), flush=True)
    if args.command == "inspect":
        return
    manifest = load(out / "manifest.json")
    takes = manifest["takes"]
    if takes:
        offset, frames = encoded_offset(out / "rehearsal.avi", takes[0]["start_draw"])
        previous = -1
        for take in takes:
            for obj in [take, *take["events"]]:
                for key in obj:
                    if key == "draw" or key.endswith("_draw"):
                        obj[key] += offset
            if not previous < take["start_draw"] < take["press_draw"] <= take["action_end_draw"] < take["end_draw"] < frames:
                raise ValueError("Invalid historical movie frame bounds: " + take["id"])
            previous = take["end_draw"]
            category = "consumable" if take["definition"].get("consume") else "ability"
            take.update(catalog_key=f"player.{category}.{take['id']}", start_frame=take["start_draw"],
                        end_frame_exclusive=take["end_draw"] + 1)
        manifest.update(draw_offset=offset, movie_frames=frames, media_path=relative(out / "rehearsal.avi"),
                        source_manifest=relative(out / "source.json"),
                        frame_convention="zero-based encoded shared-movie frames; end_frame_exclusive supplied")
    save(out / "manifest.json", manifest)
    for take in takes:
        save(out / "cases" / take["id"] / "manifest.json", dict(manifest, takes=[take], batch_manifest=relative(out / "manifest.json")))
    print(f"LEGACY_READY {len(takes)} takes; missing historical IDs: {manifest['missing_ids']}; {out}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("inspect", "capture"))
    game = parser.add_mutually_exclusive_group(required=True)
    game.add_argument("--project", type=Path)
    game.add_argument("--pack", type=Path)
    parser.add_argument("--profile", default="historical-source")
    parser.add_argument("--archived-driver", type=Path, help="native capture driver from the preserved historical snapshot")
    parser.add_argument("--ids", default="")
    parser.add_argument("--out", type=Path, default=ROOT / ".runtime/attack-history-review/captures/legacy-spell")
    parser.add_argument("--size", default="1280x800")
    parser.add_argument("--engine")
    parser.add_argument("--timeout", type=float, default=240)
    execute(parser.parse_args())


if __name__ == "__main__":
    main()
