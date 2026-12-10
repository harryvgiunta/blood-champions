"""Map proc rows to authored art families; render explicitly labelled historical previews.

python tools/attack_history/proc_capture.py map
python tools/attack_history/proc_capture.py capture --project PROJECT --ids arc,nova,bomb
The selected project's own RunDirector presentation receiver, ProcFx, ProcProjectile,
and FortuneStrikes supply the visuals. No mod RNG or damage outcome is claimed.
"""
from __future__ import annotations

import argparse
import ast
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from player_catalog import ROOT, WORK, load, save, relative, encoded_offset
from capture_guard import run_renderer

DIRECTOR = "scripts/roguelite/run_director.gd"
FX = "scripts/roguelite/proc_fx.gd"
PROJECTILE = "scripts/roguelite/proc_projectile.gd"
FORTUNE = "scripts/roguelite/fortune_strikes.gd"
FAMILY_SPECS = {
    "arc": ("arc", "dagger_arc", 0.3, 1.1, "_spawn_arc"),
    "nova": ("nova", "arrow_nova", 0.45, 1.1, "_spawn_nova"),
    "chain": ("chain", "chain_lightning", 2.0, 1.0, "_spawn_chain"),
    "bomb": ("bomb", "sticky_charge", 3.0, 1.7, "_spawn_bomb"),
    "blast": ("blast", "mace_shot", 1.8, 1.0, "_blast"),
    "splash": ("splash", "splash_shot", 3.0, 1.0, "_blast"),
    "spike": ("spike", "spike_strike", 3.0, 1.0, "_blast"),
    "whirlwind": ("whirlwind", "", 2.5, 1.0, "_blast"),
    "shockwave": ("wave", "melee_shockwave", 1.4, 1.1, "_spawn_shockwave"),
    "zone": ("zone", "aura_shot", 2.5, 3.0, "_open_zone"),
    "heal": ("heal", "health_shot", 0.0, 1.0, "execute_effect"),
    "gold": ("gold", "money_shot", 0.0, 1.0, "execute_effect"),
    "bleed": ("bleed", "", 0.0, 3.0, "_open_bleed"),
    "wound": ("wound", "time_claws", 0.0, 1.0, "execute_effect"),
    "double": ("double", "double_tap", 0.0, 1.0, "_direct_hit"),
    "crit": ("crit", "crit_blast", 3.0, 1.0, "_blast"),
    "kill": ("kill", "", 0.0, 1.0, "_on_enemy_defeated"),
}
FORTUNE_STYLES = ("shaft", "thrown", "fireball", "cinder_lance", "bone_spear", "grave_bloom", "splinter_bolt", "orrery_seed", "sword", "two_hand", "dagger")
STAT_FAMILIES = {
    "arc_chance": "arc", "nova_chance": "nova", "chain_chance": "chain", "bomb_chance": "bomb",
    "mace_chance": "blast", "spike_chance": "spike", "double_chance": "double", "splash_frac": "splash",
    "crit_burst": "crit", "shot_aura_damage": "zone", "gold_on_hit": "gold", "heal_on_hit": "heal",
    "melee_lifesteal": "heal", "melee_delay": "wound", "melee_delay_share": "wound",
    "bleed_chance": "bleed", "whirlwind_chance": "whirlwind", "heal_on_kill": "heal",
    "explode_on_kill": "blast", "shock_on_hurt": "blast", "wave_damage": "shockwave",
}


def function(text, name):
    match = re.search(r"(?m)^(?:static )?func " + re.escape(name) + r"\(", text)
    if not match:
        return "", None
    end = re.search(r"(?m)^(?:static )?func ", text[match.end():])
    stop = match.end() + end.start() if end else len(text)
    return text[match.start():stop], text.count("\n", 0, match.start()) + 1


def evidence(text, path, name, profile):
    body, line = function(text, name)
    return dict(profile=profile, path=path, function=name, line=line,
                sha256=hashlib.sha256(body.encode()).hexdigest(), source=body) if body else None


def event_branch(receiver, event):
    pattern = r'(?m)^\t\t"' + re.escape(event) + r'":\s*\n'
    match = re.search(pattern, receiver)
    if not match:
        return ""
    end = re.search(r'(?m)^\t\t"', receiver[match.end():])
    return receiver[match.start():match.end() + end.start()] if end else receiver[match.start():]


def authored_life(text, kind, fuse):
    body, _ = function(text, "_proc_projectile")
    match = re.search(r"node\.life\s*=\s*([^\n]+)", body)
    if not match:
        raise ValueError("Selected source has no authored _proc_projectile life assignment")
    expr = match[1].strip().replace("node.delay", "delay")
    tree = ast.parse(expr, mode="eval")
    allowed = (ast.Expression, ast.IfExp, ast.Compare, ast.Eq, ast.Constant, ast.Name, ast.Load, ast.BinOp, ast.Add)
    if any(not isinstance(node, allowed) for node in ast.walk(tree)):
        raise ValueError("Unsupported authored life expression; do not guess: " + expr)
    return float(eval(compile(tree, "<authored proc lifetime>", "eval"), {"__builtins__": {}}, {"kind": kind, "delay": fuse}))


def source_cases(texts, profile):
    director, fx = texts[DIRECTOR], texts[FX]
    receiver, _ = function(director, "_apply_fx")
    cases, unavailable = [], []
    for family, (event, mod, radius, seconds, spawn) in FAMILY_SPECS.items():
        branch = event_branch(receiver, event)
        spawn_body, _ = function(director, spawn)
        carrier = family in ("arc", "nova", "bomb", "shockwave")
        kill_available = bool(function(fx, "kill_pop")[0])
        if (family == "kill" and not kill_available) or (family != "kill" and not branch and not (carrier and spawn_body)):
            unavailable.append(dict(family=family, reason="No authored presentation entrypoint/event in this source revision."))
            continue
        proof = [e for e in (evidence(director, DIRECTOR, "_apply_fx", profile), evidence(director, DIRECTOR, spawn, profile)) if e]
        methods = set(re.findall(r"ProcFx\.([a-z_]+)\(", branch + spawn_body))
        if family == "kill":
            methods.add("kill_pop")
        for method in sorted(methods):
            item = evidence(fx, FX, method, profile)
            if item:
                proof.append(item)
        spec = dict(id=family, family=family, event=event, mod=mod, radius=radius, seconds=seconds,
                    receiver_event=bool(branch), receiver_has_carrier="_spawn_visual_proc(" in branch,
                    evidence=proof, capture_mode="historical_presentation_preview", gameplay_verified=False)
        if family == "kill":
            colour = re.search(r"ProcFx\.kill_pop\([\s\S]*?Color\(([^)]+)\)", spawn_body)
            if not colour:
                raise ValueError("Cannot resolve source kill receipt colour: " + profile)
            spec["kill_colour"] = [float(value.strip()) for value in colour[1].split(",")]
        if carrier:
            kind = {"arc": "dagger", "nova": "splinter", "bomb": "bomb", "shockwave": "wave"}[family]
            # These are the numeric arguments of the actual selected source's spawn call.
            numbers = re.search(r",\s*(\d+\.\d+)\s*,\s*(\d+\.\d+)\s*\)", spawn_body)
            single = re.search(r",\s*(\d+\.\d+)\s*\)\s*\n", spawn_body)
            if family == "bomb":
                speed, reach = 0.0, radius
            elif numbers:
                speed, reach = float(numbers[1]), float(numbers[2])
            elif single:
                speed, reach = float(single[1]), 0.0
            else:
                raise ValueError(f"Cannot resolve authored {profile}/{spawn} projectile arguments")
            spec.update(speed=speed, flight_radius=reach, fuse=1.2,
                        flight_life=authored_life(director, kind, 1.2))
            homing = re.search(r"node\.homing_turn\s*=\s*([\d.]+)", spawn_body)
            spec["homing_turn"] = float(homing[1]) if homing else 0.0
            spec["seconds"] = max(seconds, spec["flight_life"])
            spec["evidence"].append(evidence(director, DIRECTOR, "_proc_projectile", profile))
            spec["evidence"].append(dict(profile=profile, path=PROJECTILE,
                sha256=hashlib.sha256(texts[PROJECTILE].encode()).hexdigest(), note="Actual source projectile owns visual construction, motion, contact and fuse."))
        cases.append(spec)
    fortune = texts.get(FORTUNE, "")
    if function(fortune, "draw")[0]:
        for style in FORTUNE_STYLES:
            cases.append(dict(id="fortune." + style, family="fortune." + style, style=style, mod="",
                              seconds=1.0, evidence=[evidence(fortune, FORTUNE, "draw", profile)],
                              capture_mode="historical_presentation_preview", gameplay_verified=False))
    # The original generic art remains selectable even after bespoke consequences landed.
    for method in ("ring", "flare", "lightning"):
        proof = evidence(fx, FX, method, profile)
        if proof:
            cases.append(dict(id="legacy." + method, family="legacy." + method, mod="", seconds=1.0,
                              evidence=[proof], capture_mode="historical_presentation_preview", gameplay_verified=False))
    interval = re.search(r"const INTERVAL\s*:?=\s*([\d.]+)", fortune)
    return dict(profile=profile, cases=cases, unavailable=unavailable,
                fortune_interval_seconds=float(interval[1]) if interval else 0.0,
                source_hashes={path: hashlib.sha256(text.encode()).hexdigest() for path, text in texts.items()})


def texts_at(project):
    texts = {}
    for path in (DIRECTOR, FX, PROJECTILE, FORTUNE):
        source = project / path
        if source.is_file():
            texts[path] = source.read_text(encoding="utf-8")
        elif path != FORTUNE:
            raise FileNotFoundError(source)
    return texts


def map_rows():
    catalog = load(WORK / "player_catalog.json")["entries"]
    plans = {r["catalog_key"]: r for r in load(WORK / "player_capture_plan.json")["proc_cases"]}
    rows = []
    for row in catalog:
        if row["category"] != "proc":
            continue
        key = row["key"]
        plan = plans[key]
        stats = plan.get("stats", [])
        families = sorted({STAT_FAMILIES[k] for k in stats if k in STAT_FAMILIES})
        alias = []
        status = "authored_visual_family"
        if not plan.get("ready", True):
            status = "ready_false_no_footage"
            families = []
        elif "fortune_strikes." in key:
            style = key.rsplit(".", 1)[1]
            families = ["fortune." + ("dagger" if style in ("unarmed", "shield") else style)]
        elif any(k.startswith("echo_") for k in stats):
            families = ["fortune." + style for style in FORTUNE_STYLES]
        elif not families:
            status = "existing_attack_alias_no_unique_proc_art"
            if "aura_damage" in stats:
                status = "damage_clock_no_authored_visual"
            elif any(k.startswith("ability_") or k == "spell_damage_mult" for k in stats):
                alias = ["player.ability.fireball", "player.ability.quick_cut"]
            elif key.endswith("twin_edge_guard") or "passive_block_chance" in stats:
                alias = ["player.attack.sword_arming.block", "player.attack.shield_buckler.block"]
            elif key.endswith("knockabout_stagger"):
                alias = ["player.attack.club_makeshift.overhead", "player.attack.branch_heavy.overhead"]
            elif "slide_damage" in stats:
                alias = ["ordinary sprint-slide / existing contact response"]
            else:
                alias = ["player.attack.bow_short.shoot"]
        rows.append(dict(catalog_key=key, name=row["name"], current=row["current"], status=status,
                         visual_families=families, attack_aliases=alias, owners=row["owners"],
                         source_evidence=row.get("source_evidence", []), callback=plan.get("callback"),
                         notes=("No new proc artwork is implied by altered damage, rate, target count, recovery, trajectory or a repeated existing cast. "
                                "Fortune dagger/unarmed/shield use the same small edge in the actual draw function."
                                if not families or "fortune" in key else "Modifier tint/scale are parameters of the named authored family, not new fabricated families.")))
    return rows


def build_map():
    profiles = [source_cases(texts_at(ROOT), "working-tree")]
    result = subprocess.run(["git", "log", "--all", "--format=%H", "--", FX, PROJECTILE, FORTUNE],
                            cwd=ROOT, capture_output=True, text=True, check=True)
    for commit in dict.fromkeys(result.stdout.splitlines()):
        texts = {}
        for path in (DIRECTOR, FX, PROJECTILE, FORTUNE):
            result = subprocess.run(["git", "show", f"{commit}:{path}"], cwd=ROOT, capture_output=True, encoding="utf-8")
            if result.returncode == 0:
                texts[path] = result.stdout
        if all(path in texts for path in (DIRECTOR, FX, PROJECTILE)):
            profiles.append(source_cases(texts, "git-" + commit))
    rows = map_rows()
    families = sorted({case["family"] for p in profiles for case in p["cases"]})
    report = dict(schema=1, capture_mode="historical_presentation_preview", gameplay_verified=False,
                  mod_rows=rows, families=families, source_profiles=profiles,
                  notes="Families are actual source entrypoints/consequences. Per-profile unavailable events are not replaced. Whole selected historical projects/packs must retain their own shaders/assets.",
                  counts=dict(mod_rows=len(rows), families=len(families), profiles=len(profiles),
                              statuses={status: sum(r["status"] == status for r in rows) for status in sorted({r["status"] for r in rows})}))
    save(WORK / "proc_visual_map.json", report)
    print(json.dumps(report["counts"]))


def capture(args):
    sys.path.insert(0, str(ROOT / "tools"))
    from run_tests import engine_path
    project = args.project.resolve(strict=True)
    plan = source_cases(texts_at(project), args.profile)
    ids = args.ids or os.environ.get("IRONWOOD_PROC_IDS", "")
    chosen = ids.split(",") if ids else [case["id"] for case in plan["cases"]]
    lookup = {case["id"]: case for case in plan["cases"]}
    if len(chosen) != len(set(chosen)) or any(id not in lookup for id in chosen):
        raise SystemExit("Unknown/unavailable proc family for this source: " + ids)
    args.out.mkdir(parents=True, exist_ok=True)
    batch = Path(tempfile.mkdtemp(prefix="proc-", dir=args.out.resolve()))
    binary = Path(args.engine or engine_path()).resolve()
    if binary.name.endswith("_console.exe"):
        renderer = binary.with_name(binary.name.removesuffix("_console.exe") + ".exe")
        if renderer.is_file():
            binary = renderer
    driver_bytes = (ROOT / "tools/attack_history/proc_capture.gd").read_bytes()
    for id in chosen:
        dest = batch / id
        dest.mkdir()
        with tempfile.TemporaryDirectory(prefix="blood-proc-archive-") as sandbox:
            temp = Path(sandbox)
            driver = temp / "proc_capture.gd"
            driver.write_bytes(driver_bytes)
            config = dict(plan, cases=[lookup[id]])
            save(temp / "plan.json", config)
            source = dict(profile=args.profile, project=str(project), pack=str(args.pack.resolve()) if args.pack else None,
                          driver_sha256=hashlib.sha256(driver_bytes).hexdigest(), source_hashes=plan["source_hashes"],
                          capture_mode="historical_presentation_preview", gameplay_verified=False,
                          source_note="--project supplies matching unpacked source for argument/provenance inspection; --pack, when supplied, is the rendering authority.")
            if args.pack:
                with args.pack.open("rb") as stream:
                    source["pck_sha256"] = hashlib.file_digest(stream, "sha256").hexdigest()
            save(dest / "source.json", source)
            env = os.environ.copy()
            env.update(APPDATA=sandbox, LOCALAPPDATA=sandbox, XDG_DATA_HOME=sandbox, XDG_CONFIG_HOME=sandbox,
                       XDG_CACHE_HOME=sandbox, HOME=sandbox, IRONWOOD_MOUSE_CAPTURE="0", IRONWOOD_PROC_PROFILE=sandbox,
                       IRONWOOD_PROC_OUT=str(dest), IRONWOOD_PROC_PLAN=str(temp / "plan.json"))
            command = [str(binary), "--path", str(temp if args.pack else project), "--windowed", "--resolution", args.size,
                       "--fixed-fps", "60", "--disable-vsync"]
            if args.pack:
                command += ["--main-pack", str(args.pack.resolve())]
            command += ["--script", str(driver), "--write-movie", str(dest / "rehearsal.avi"), "--", "--no-mouse-capture"]
            with (dest / "godot.log").open("wb") as log:
                result = run_renderer(command, env=env, cwd=project, log=log, timeout=180)
            text = (dest / "godot.log").read_text(encoding="utf-8", errors="replace")
            if result.returncode or "PROC_PREVIEW_OK" not in text or "ERROR:" in text:
                raise SystemExit("Proc preview failed: " + str(dest / "godot.log"))
            manifest = load(dest / "manifest.json")
            [take] = manifest["takes"]
            offset, frames = encoded_offset(dest / "rehearsal.avi", take["start_draw"])
            for obj in [take, *take["events"]]:
                for key in obj:
                    if key == "draw" or key.endswith("_draw"):
                        obj[key] += offset
            if not 0 <= take["start_draw"] < take["press_draw"] <= take["action_end_draw"] < take["end_draw"] < frames:
                raise ValueError("Invalid proc encoded frame bounds")
            take.update(start_frame=take["start_draw"], end_frame_exclusive=take["end_draw"] + 1)
            manifest.update(draw_offset=offset, movie_frames=frames)
            save(dest / "manifest.json", manifest)
        print(dest, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("map")
    cap = commands.add_parser("capture")
    cap.add_argument("--project", type=Path, default=ROOT)
    cap.add_argument("--pack", type=Path)
    cap.add_argument("--profile", default="working-tree")
    cap.add_argument("--ids", default="")
    cap.add_argument("--out", type=Path, default=ROOT / ".runtime/attack-history-review/captures/proc")
    cap.add_argument("--engine")
    cap.add_argument("--size", default="1280x720")
    args = parser.parse_args()
    build_map() if args.command == "map" else capture(args)


if __name__ == "__main__":
    main()
