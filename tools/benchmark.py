"""Measure the playable world on a real display; compare equal-scene workloads.

python tools/benchmark.py --output .runtime/before.json
python tools/benchmark.py --output .runtime/after.json --compare .runtime/before.json
"""
import argparse
import hashlib
import json
import os
import math
from pathlib import Path
from statistics import median
import shutil
import subprocess
import tempfile

from run_tests import ROOT, engine_path


def capture(project, size, scopes, captures, encounter, pack=None, activation=False, hitch_ms=None, via_play=False, gates=False):
    with tempfile.TemporaryDirectory(prefix="blood-frames-") as tmp:
        report = Path(tmp) / "frames.json"
        env = {**os.environ, **dict.fromkeys(("APPDATA", "LOCALAPPDATA", "HOME", "XDG_DATA_HOME",
                                             "XDG_CONFIG_HOME", "XDG_CACHE_HOME"), tmp),
               "BC_FRAME_REPORT": str(report), "BC_GATE_PROFILE": tmp,
               "BC_FRAME_CAPTURES": str(captures.resolve()) if captures else "",
               "BC_FRAME_ACTIVATION": str(int(activation)),
               "BC_FRAME_HITCH_MS": str(hitch_ms or 0),
               "BC_FRAME_PLAY": str(int(via_play)),
               "BC_FRAME_WORKLOAD": encounter,
               "BC_FRAME_SCOPES": str(int(scopes)), "IRONWOOD_MOUSE_CAPTURE": "0"}
        engine = Path(engine_path()).resolve()
        # Launch the engine itself, not the Windows console forwarding process.
        if engine.name.endswith("_console.exe"):
            binary = engine.with_name(engine.name.removesuffix("_console.exe") + ".exe")
            if binary.is_file():
                engine = binary
        # Use this checkout's driver for *both* sides, even if the imported
        # baseline or shipped pack contains an older copy (or none at all).
        name = "stage_transition_pacing.gd" if gates else "frame_benchmark.gd"
        driver = shutil.copy(ROOT / "tools" / name, tmp)
        shutil.copy(ROOT / "tools/replay_entry.gd", tmp)
        if pack:
            # Match the shipped resources, not a similarly named loose file in
            # the checkout. Only the measurement driver lives outside the pack.
            source = ["--path", tmp, "--main-pack", str(pack)]
        else:
            source = ["--path", str(project.resolve())]
        args = [str(engine), *source, "--windowed", "--resolution", size,
                "--disable-vsync", "--max-fps", "0", "--script", driver, "--", "--no-mouse-capture"]
        if gates:
            args.append("--via-play")
        try:
            p = subprocess.run(args, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               encoding="utf-8", errors="replace", timeout=120)
        except subprocess.TimeoutExpired as exc:
            log = exc.output.decode("utf-8", errors="replace") if isinstance(exc.output, bytes) else (exc.output or "")
            raise SystemExit(f"Timed out capturing {project}\n{log[-4096:]}") from exc
        if p.returncode or "SCRIPT ERROR:" in p.stdout or "ERROR:" in p.stdout:
            errors = [line for line in p.stdout.splitlines() if "ERROR:" in line]
            raise SystemExit("\n".join(errors[:12]) or p.stdout[-3000:] or f"Benchmark failed (exit {p.returncode})")
        if gates:
            rows = [json.loads(line.removeprefix("STAGE_TRANSITION ")) for line in p.stdout.splitlines()
                    if line.startswith("STAGE_TRANSITION ")]
            if [r["route"] for r in rows] != ["start", "wilderness", "wilderness", "arena", "caves", "wipe"]:
                raise SystemExit("Incomplete real gate replay")
            for row in rows:
                print(f"  {row['route']:8} to ready {row['request_to_ready_us']/1000:7.2f} ms;"
                      f" worst to ready {row['peak_through_ready_us']/1000:7.2f},"
                      f" after {row['peak_after_us']/1000:7.2f} ms", flush=True)
            return {"gates": rows, "size": size}
        if captures:
            if "FRAME_CAPTURES_OK" not in p.stdout:
                raise SystemExit("Scene capture did not complete")
            return None
        if not report.exists():
            raise SystemExit("No rendered frame report")
        result = json.loads(report.read_text(encoding="utf-8"))
        for name, row in result["areas"].items():
            if row["frames"] < 1 or row["draws"] <= 0 or row["physics_ticks"] < result["sample_ticks"]:
                raise SystemExit(f"Incomplete rendered sample: {name}: {row}")
            print(f"  {name:12} {row['fps']:7.1f} FPS  p95 {row['p95_ms']:6.2f}  p99 {row['p99_ms']:6.2f}"
                  f"  worst {row['worst_ms']:7.2f} ms", flush=True)
        if activation:
            entries = result.get("activation", {})
            if set(entries) != {"town", "wilderness", "caves", "arena"}:
                raise SystemExit("Incomplete activation report")
            print("  Activation (wall ms; first frame includes build; tails exclude it):")
            for name in ("town", "wilderness", "caves", "arena"):
                entry = entries[name]
                frames = entry["frame_intervals_us"]
                tail = entry["warmup_tail"]
                if (len(frames) < 2 or tail["frames"] != len(frames) - 1
                        or not 0 <= entry["build_end_to_next_frame_us"] <= frames[0] - entry["build_us"]):
                    raise SystemExit(f"Incomplete activation sample: {name}")
                print(f"  {name:12} build {entry['build_us'] / 1000:7.2f}  first {frames[0] / 1000:7.2f}"
                      f"  warm p99 {tail['p99_ms']:6.2f}  worst {tail['worst_ms']:6.2f}", flush=True)
        return result


def signature(r):
    return [r[k] for k in ("version", "engine", "gpu", "cpu", "renderer", "display", "size", "vsync",
                            "max_fps", "physics_hz", "seed", "warm_ticks", "sample_ticks", "scopes")] + [
                                "activation" in r, "play_to_world" in r, r.get("hitch_budget_us", 0)]


def workload(r):
    encounter = r.get("workload", "game" if "brood_at_start" in r["areas"]["caves"] else "faction")
    return encounter, {a: (v["casts"], v["mobs_at_start"], v["mobs_at_end"],
                           v.get("brood_at_start", 0), v.get("brood_at_end", 0)) for a, v in r["areas"].items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--project", type=Path, default=ROOT, help="Imported game project to replay with this driver")
    source.add_argument("--pack", type=Path, help="Benchmark an exported PCK from an empty project directory")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--compare", type=Path, help="Fail if any scene gains less than 80%% FPS or has worse p99")
    parser.add_argument("--runs", type=int, default=3, choices=range(1, 10))
    parser.add_argument("--size", default="1280x800")
    parser.add_argument("--workload", choices=["game", "faction"], default="game",
                        help="game: shipping encounters; faction: reproduce the pre-horde baseline without added content")
    parser.add_argument("--captures", type=Path, help="Save one PNG per scene, outside the timing interval")
    parser.add_argument("--activation", action="store_true",
                        help="Align builds to frame boundaries and report unscored activation and warm-up spikes")
    parser.add_argument("--scopes", action="store_true", help="Enable game call-tree profiling (compare like for like)")
    parser.add_argument("--via-play", action="store_true", help="Measure live areas after pressing Play on the first title draw")
    parser.add_argument("--gates", action="store_true", help="Measure real Play, fresh Forest floors, Blood Pit, boss-gated Cave and wipe; --hitch-ms gates every transition and tail frame")
    parser.add_argument("--hitch-ms", type=float, metavar="MS",
                        help="Fail on even one active frame over MS (including post-entry warm-up with --activation)")
    args = parser.parse_args()
    if args.gates and (args.activation or args.captures or args.compare or args.workload != "game"):
        parser.error("--gates is a separate live-door replay, not a throughput comparison")
    if args.via_play and args.activation:
        parser.error("--activation measures direct world construction; --via-play measures the actual asynchronous title door instead")
    if args.hitch_ms is not None and (not math.isfinite(args.hitch_ms) or args.hitch_ms <= 0):
        parser.error("--hitch-ms must be finite and positive")
    if args.compare and args.output.resolve() == args.compare.resolve():
        parser.error("the candidate output must not overwrite the baseline")
    baseline = json.loads(args.compare.read_text(encoding="utf-8")) if args.compare else []
    if args.compare and not baseline:
        parser.error("the baseline contains no replays")
    pack = args.pack.resolve(strict=True) if args.pack else None
    if pack == args.output.resolve():
        parser.error("the measurement output must not overwrite the game pack")
    if pack:
        with pack.open("rb") as fp:
            pack_hash = hashlib.file_digest(fp, "sha256").hexdigest()
    if args.captures:
        args.captures.mkdir(parents=True, exist_ok=True)
        # A PNG readback can stall long enough to change the Pit's *real*
        # adaptive spawn cap. Never take pictures in a scored process.
        capture(args.project, args.size, False, args.captures, args.workload, pack, via_play=args.via_play)
    runs = []
    for i in range(args.runs):
        print(f"Replay {i + 1}/{args.runs}", flush=True)
        replay = capture(args.project, args.size, args.scopes, None, args.workload, pack, args.activation, args.hitch_ms, args.via_play, args.gates)
        if pack:
            replay["pck_sha256"] = pack_hash
        runs.append(replay)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(runs, indent=2) + "\n", encoding="utf-8")
    if args.gates:
        missed = [f"{row['route']}: {max(row['peak_through_ready_us'], row['peak_after_us']) / 1000:.2f} ms"
                  for replay in runs for row in replay["gates"] if args.hitch_ms is not None and
                  max(row["peak_through_ready_us"], row["peak_after_us"]) > args.hitch_ms * 1000]
        if missed:
            raise SystemExit(f"Gate budget ({args.hitch_ms} ms): " + "; ".join(missed))
        return 0
    if args.hitch_ms is not None:
        failures = []
        for index, replay in enumerate(runs, 1):
            for area, row in replay["areas"].items():
                if not row["casts"]:
                    failures.append(f"Replay {index}, {area}: fireball never cast")
                if row["worst_ms"] > args.hitch_ms:
                    failures.append(f"Replay {index}, {area}: {row['worst_ms']:.2f} ms in play")
                if args.activation:
                    tail = replay["activation"][area]["warmup_tail"]["worst_ms"]
                    if tail > args.hitch_ms:
                        failures.append(f"Replay {index}, {area}: {tail:.2f} ms after entry")
        if failures:
            raise SystemExit(f"Hitch gate ({args.hitch_ms} ms):\n" + "\n".join(failures))
    if any(signature(r) != signature(runs[0]) for r in baseline + runs):
        raise SystemExit("Incompatible renderer, hardware, seed or pacing")
    if any(workload(r) != workload(runs[0]) for r in baseline + runs):
        if baseline:
            raise SystemExit("Different encounters, casts or opening/closing crowds; refusing an unequal-workload speedup")
        print("Live crowd counts differed between replays. Report retained; not an equal-workload A/B.")
    if not baseline:
        return 0
    ok = True
    for area in runs[0]["areas"]:
        def stat(group, key):
            return median(r["areas"][area][key] for r in group)
        ratio = stat(runs, "fps") / stat(baseline, "fps")
        tail = stat(runs, "p99_ms")
        print(f"{area:12} {ratio:5.2f}x  p99 {stat(baseline, 'p99_ms'):.2f} -> {tail:.2f} ms")
        ok &= ratio >= 1.80 and tail <= stat(baseline, "p99_ms")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
