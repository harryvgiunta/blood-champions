"""Opt-in rendered first-use hitch gate. Needs a real display, imported project (or PCK), and Godot.

  python tools/cast_hitch.py
  python tools/cast_hitch.py --baseline ../before --candidate ../after --budget-ms 25
  python tools/cast_hitch.py --skills fireball fire_ray piercing_shot quick_cut --candidate game.pck

One fresh process/profile per skill and source, serially. In each process: press the real title's
Play, enter its world, then a seeded arena and dressed actors, idle, first numbered cast, recovery and repeat.
'First' means first activation in that process, NOT an empty GPU driver/OS filesystem cache.
The 60 FPS cap is real-time, not --fixed-fps. Default 25 ms allows half a nominal 60 Hz frame
of slack. Every candidate cast interval must meet the budget, including the press interval and
one second after the later of the final wound and cast end. Idle and optional baseline are
diagnostic (not subtracted or gated). Reports keep every ordered interval, even on budget failure.
Run on a quiet desktop at the same window size/driver; frame_post_draw measures consecutive
renderer draw boundaries, not physical scanout. This is deliberately NOT in run_tests.py.
"""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from run_tests import ROOT, engine_path

SKILLS = ("fireball", "fire_ray", "piercing_shot", "quick_cut")


def capture(source, skill, args, output):
    engine = Path(engine_path()).resolve()
    if engine.name.endswith("_console.exe"):
        gui = engine.with_name(engine.name.removesuffix("_console.exe") + ".exe")
        if gui.is_file():
            engine = gui
    with tempfile.TemporaryDirectory(prefix="bc-cast-") as tmp:
        # user:// is resolved by autoloads before the SceneTree driver can run.
        env = {**os.environ, **dict.fromkeys(("APPDATA", "LOCALAPPDATA", "HOME", "XDG_DATA_HOME",
               "XDG_CONFIG_HOME", "XDG_CACHE_HOME"), tmp), "BC_CAST_PROFILE": tmp,
               "BC_CAST_PHASES": str(int(args.phases)),
               "BC_CAST_ID": skill, "BC_CAST_TITLE_DRAWS": str(args.title_draws), "IRONWOOD_MOUSE_CAPTURE": "0"}
        # Use identical tools on both sides. In PCK mode keep even the driver directory
        # outside --path (no res:// fallback to a loose project or packaged tools).
        scripts = Path(tmp) / "scripts"
        scripts.mkdir()
        driver = Path(shutil.copy(ROOT / "tools/cast_hitch.gd", scripts))
        fixture = Path(shutil.copy(ROOT / "tools/spell_rehearsal.gd", scripts))
        shutil.copy(ROOT / "tools/proc_rehearsal.gd", scripts)
        entry = Path(shutil.copy(ROOT / "tools/replay_entry.gd", scripts))
        if source.is_dir():
            target = ["--path", str(source)]
        else:
            empty = Path(tmp) / "empty"
            empty.mkdir()
            target = ["--path", str(empty), "--main-pack", str(source)]
        cmd = [engine, *target, "--windowed", "--resolution", args.size, "--disable-vsync", "--max-fps",
               "60", "--script", str(driver), "--", "--no-mouse-capture"]
        log = output.with_suffix(".log")
        try:
            with log.open("wb") as stream:
                run = subprocess.run(cmd, cwd=tmp, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=100)
        except subprocess.TimeoutExpired:
            raise SystemExit(f"Timeout running {skill}; see {log}")
        text = log.read_text(encoding="utf-8", errors="replace")
        rows = [line.removeprefix("CAST_HITCH_JSON ") for line in text.splitlines() if line.startswith("CAST_HITCH_JSON ")]
        if run.returncode or "ERROR:" in text or len(rows) != 1:
            errors = [line for line in text.splitlines() if "ERROR:" in line]
            detail = "\n".join(errors[:10]) if errors else text[-1500:]
            raise SystemExit(f"Incomplete {skill} replay: {log}\n{detail}")
        data = json.loads(rows[0])
        data.update(source=str(source), driver_sha256=hashlib.sha256(driver.read_bytes()).hexdigest(),
                    entry_sha256=hashlib.sha256(entry.read_bytes()).hexdigest(),
                    fixture_sha256=hashlib.sha256(fixture.read_bytes() + (scripts / "proc_rehearsal.gd").read_bytes()).hexdigest(),
                    budget_ms=args.budget_ms)
    if data["skill"] != skill or len(data["casts"]) != 2 or not data["idle_intervals_us"]:
        raise SystemExit(f"Missing idle or cast pair: {log}")
    idle = data["idle_intervals_us"]
    data["idle_worst_ms"] = max(idle) / 1000
    print(f"{output.stem}  Play to world: {data['play_to_world_us']/1e6:.2f}s ({data['play_to_world_draws']} draws);"
          f"  idle: {data['idle_worst_ms']:.2f} ms (frame {idle.index(max(idle))})")
    passed = True
    for attempt, row in zip(("first", "warm"), data["casts"]):
        frames = row["draw_intervals_us"]
        if (not frames or len(frames) != len(row["phases"]) or row["damage"] <= 0 or
                not 0 <= row["press_after_anchor_us"] <= frames[0] - row["press_call_us"] or
                row["tail_end_tick"] - max(row["end_tick"], row["last_wound_tick"]) < data["tail_ticks"]):
            raise SystemExit(f"Incomplete {attempt} capture: {log}")
        worst = max(frames)
        i = frames.index(worst)
        over = sum(us > args.budget_ms * 1000 for us in frames)
        row.update(worst_ms=worst / 1000, worst_frame=i, worst_phase=row["phases"][i], over_budget=over)
        print(f"  {attempt:5} {worst/1000:7.2f} ms  frame {i:<3} {row['worst_phase']:<23}"
              f"  {over}/{len(frames)} over {args.budget_ms:g} ms; {data['weapon']}, damage {row['damage']:.1f}", flush=True)
        passed &= over == 0
    output.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    return data, passed


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--baseline", type=Path, help="Optional imported project directory or PCK (diagnostic)")
    parser.add_argument("--candidate", type=Path, default=ROOT, help="Imported project directory or PCK to gate")
    parser.add_argument("--skills", nargs="+", choices=SKILLS, default=list(SKILLS),
                        help="Default: cold and repeat fireball, held ray, bow skill and melee skill.")
    parser.add_argument("--budget-ms", type=float, default=25.0, help="Maximum permitted candidate draw interval")
    parser.add_argument("--size", default="1280x800")
    parser.add_argument("--phases", action="store_true", help="Record idle wait, physics, idle work, render submission and cue-call microseconds per frame for diagnosis")
    parser.add_argument("--title-draws", type=int, default=1, help="Draws at title before pressing Play (1 = immediate)")
    parser.add_argument("--out", type=Path, default=ROOT / ".runtime/cast_hitch", help="Parent for unique report directory")
    args = parser.parse_args()
    if not math.isfinite(args.budget_ms) or args.budget_ms <= 0 or args.title_draws < 1:
        parser.error("budget must be finite and positive; title needs at least one draw")
    if len(set(args.skills)) != len(args.skills):
        parser.error("duplicate skill")
    targets = [("baseline", args.baseline)] if args.baseline else []
    targets.append(("candidate", args.candidate))
    args.out.mkdir(exist_ok=True, parents=True)
    dest = Path(tempfile.mkdtemp(prefix="take-", dir=args.out.resolve()))
    print(f"Reports: {dest}", flush=True)
    ok = True
    for skill in args.skills:
        reference = None
        for label, target in targets:
            data, met = capture(target.resolve(strict=True), skill, args, dest / f"{label}-{skill}.json")
            if label == "baseline":
                reference = data
                continue
            if reference:
                for key in ("engine", "renderer", "gpu", "cpu", "display", "size", "vsync", "max_fps", "physics_hz",
                            "weapon", "seed", "title_draws", "tail_ticks", "driver_sha256", "fixture_sha256", "entry_sha256"):
                    if data[key] != reference[key]:
                        raise SystemExit(f"Unequal A/B conditions for {skill}: {key}")
                for attempt, (old, new) in enumerate(zip(reference["casts"], data["casts"])):
                    print(f"  A/B {'warm' if attempt else 'first'} worst-frame change: "
                          f"{new['worst_ms'] - old['worst_ms']:+.2f} ms")
            ok &= met
    print("PASS" if ok else "FAIL: at least one candidate cast frame exceeded the wall-time budget")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
