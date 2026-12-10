"""Read-only source/footage inventory and isolated ordinary-attack capture launcher.

Inventory: python tools/attack_history/player_catalog.py inventory
Capture:   python tools/attack_history/player_catalog.py capture --ids sword_arming.overhead
No gameplay files are written. Movie rendering is opt-in through the capture subcommand.
"""
from __future__ import annotations

import argparse
import collections
from concurrent.futures import ThreadPoolExecutor
from fractions import Fraction
import hashlib
import io
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

from capture_guard import run_renderer

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".runtime/attack-history-review/work"
RULES = "scripts/ability_rules.gd"
ITEMS = "scripts/player_state.gd"
MODS = "scripts/roguelite/mod_catalog.gd"
VARIANTS = ("overhead", "diagonal_left", "diagonal_right", "stab")
PROC_KEYS = {
    "arc_chance", "nova_chance", "chain_chance", "bomb_chance", "mace_chance",
    "spike_chance", "double_chance", "splash_frac", "crit_burst", "shot_aura_damage",
    "gold_on_hit", "heal_on_hit", "melee_lifesteal", "melee_delay", "melee_delay_share",
    "bleed_chance", "whirlwind_chance", "heal_on_kill", "explode_on_kill", "shock_on_hurt",
    "wave_damage", "aura_damage", "scatter_chance", "split_shots", "homing", "ricochet",
    "pierce", "pierce_growth", "shot_size", "spread_add", "ability_recast_chance",
    "extra_arrow_chance", "ability_pierce", "bow_spiral", "arrow_split", "projectile_bounce",
    "arrow_homing", "ability_radius", "ability_cleave", "passive_block_chance", "bow_no_nock",
    "echo_one_chance", "echo_two_chance", "echo_three_chance", "slide_damage",
    "throw_burst_chance", "throw_fan", "triple_throw_chance", "double_burst_chance",
    "roll_repel", "throw_void", "roll_blades", "throw_spin", "throw_homing",
}


def load(path):
    return json.loads(Path(path).read_text(encoding="utf-8-sig"))


def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def relative(path):
    path = Path(path)
    try:
        return path.resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return path.as_posix()


def dictionaries(text):
    """Balanced literal spans; comments and strings never affect brace depth."""
    stack = []
    quote = escape = comment = False
    for at, char in enumerate(text):
        if comment:
            if char == "\n":
                comment = False
            continue
        if quote:
            if escape:
                escape = False
            elif char == "\\":
                escape = True
            elif char == '"':
                quote = False
            continue
        if char == "#":
            comment = True
        elif char == '"':
            quote = True
        elif char == "{":
            stack.append(at)
        elif char == "}" and stack:
            start = stack.pop()
            yield start, at + 1, text[start:at + 1]


def field(text, key, default=""):
    match = re.search(r'"' + re.escape(key) + r'"\s*:\s*"([^"\\]*(?:\\.[^"\\]*)*)"', text)
    return match[1] if match else default


def definitions(text, keyed=False):
    for start, end, block in dictionaries(text):
        if keyed:
            match = re.search(r'"([\w]+)"\s*:\s*$', text[max(0, start - 100):start])
        else:
            # Compatibility metadata may precede the ID. Stop at nested dictionaries
            # so an outer table is never mistaken for one of its entries.
            match = re.match(r'\{[^{}]*?"id"\s*:\s*"([\w]+)"', re.sub(r'(?m)^\s*#.*$', '', block))
        if not match:
            continue
        yield match[1], block, text.count("\n", 0, start) + 1


def sources(path):
    yield "working-tree", (ROOT / path).read_text(encoding="utf-8"), None
    result = subprocess.run(["git", "log", "--all", "--format=%H", "--", path], cwd=ROOT,
                            capture_output=True, text=True, check=True)
    for commit in dict.fromkeys(result.stdout.splitlines()):
        result = subprocess.run(["git", "show", f"{commit}:{path}"], cwd=ROOT,
                                capture_output=True, encoding="utf-8")
        if result.returncode == 0:
            yield "git-" + commit[:12], result.stdout, commit


def entry(key, name, category, owners, kind, capture_id, paths, notes=""):
    return dict(key=key, name=name, side="player", category=category, owners=owners,
                capture_kind=kind, capture_id=capture_id, source_paths=paths,
                notes=notes, historical_keys=[], source_evidence=[], current=False)


def proc_trigger(stats):
    keys = set(stats)
    if "slide_damage" in keys:
        return "WarbandBody slide contact", "Sprint-slide physically through a hostile."
    if any(k.startswith("echo_") for k in keys):
        return "ProcEngine.on_hit -> FortuneStrikes.enqueue/advance", "Land a direct hit on a surviving hostile within the active stage; retain the delayed volley."
    if "wave_damage" in keys:
        return "ProcEngine.on_melee_swing -> RunDirector.execute_effect(shockwave)", "Commit an equipped ordinary melee cut toward two live hostiles."
    if keys & {"heal_on_kill", "explode_on_kill"}:
        return "ProcEngine.on_kill -> RunDirector.execute_effect", "Kill one hostile with a real equipped attack; place a second within the splash radius."
    if "shock_on_hurt" in keys:
        return "ProcEngine.on_player_damaged -> RunDirector.execute_effect(blast)", "Receive an actual hostile hit with a second hostile in the retaliation radius."
    if "aura_damage" in keys:
        return "RunPlayer._apply_aura", "Stand beside a live hostile and allow the aura's damage clock to run."
    if "ability_recast_chance" in keys:
        return "RunPlayer.ability_recast_roll -> AbilityRunner", "Equip the modifier and cast an eligible real ability; record the accepted recast cue."
    if "passive_block_chance" in keys:
        return "RunPlayer.passive_block_roll -> WarbandBody", "Equip a shield and receive a real frontal hostile hit without manually guarding."
    if keys & {"extra_arrow_chance", "arrow_split", "bow_spiral", "arrow_homing", "projectile_bounce", "ability_pierce", "ability_radius", "ability_cleave", "bow_no_nock"}:
        return "RunPlayer.fire_plan / ability_* -> WarbandAbilities", "Use the row's tagged weapon family; perform a real shot or equipped cast with targets and terrain for its flight/contact consequence."
    if keys & {"scatter_chance", "split_shots", "homing", "ricochet", "pierce", "pierce_growth", "shot_size", "spread_add"}:
        return "ProcEngine.on_weapon_fire -> RunPlayer.fire_plan", "Loose a real equipped bow toward multiple live targets and terrain."
    if keys & {"melee_lifesteal", "melee_delay", "melee_delay_share", "bleed_chance", "whirlwind_chance"}:
        return "ProcEngine.on_hit -> RunDirector.execute_effect", "Land a real equipped melee cut on a surviving hostile; keep a second nearby and observe the delayed tail."
    return "ProcEngine.on_hit -> RunDirector.execute_effect", "Land a real equipped attack on a surviving hostile with nearby additional victims; use a seeded successful proc roll, not a VFX invocation."


def catalog():
    entries = {}
    for profile, text, commit in sources(RULES):
        for id, block, line in definitions(text):
            category = "consumable" if field(block, "consume") or id in ("bandage", "healing_potion") else "ability"
            key = f"player.{category}.{id}"
            row = entries.setdefault(key, entry(key, field(block, "name", id).title(), category,
                [], "player_ability", id, [RULES, "scripts/archer.gd", "scripts/warband/warband_abilities.gd"]))
            owner = field(block, "item", "any") or "unarmed"
            if owner not in row["owners"]:
                row["owners"].append(owner)
            row["current"] |= profile == "working-tree"
            row["source_evidence"].append(dict(profile=profile, commit=commit, path=RULES, line=line,
                definition_sha256=hashlib.sha256(block.encode()).hexdigest(), animation=field(block, "animation")))
    weapons = {}
    for profile, text, commit in sources(ITEMS):
        for id, block, line in definitions(text, keyed=True):
            kind = field(block, "kind")
            if kind not in ("bow", "sword", "dagger", "staff", "shield"):
                continue
            item = weapons.setdefault(id, dict(id=id, name=field(block, "name", id), kind=kind,
                grip=field(block, "grip"), current=False, evidence=[]))
            item["current"] |= profile == "working-tree"
            item["evidence"].append(dict(profile=profile, commit=commit, path=ITEMS, line=line))
    cases = []
    historical_cases = []

    def action(item, verb, variant="", hand="right", main=None, off="", charge=0.98, nock=1, historical_only=False):
        id = f"{item['id']}.{variant or verb}"
        if hand == "left":
            id += ".offhand"
        if verb == "shoot" and charge < 0.9:
            id += ".partial"
        if nock > 1:
            id += f".nock{nock}"
        if verb == "combo":
            id += "." + verb
        key = "player.attack." + id
        if item["id"] == "sword_great" and variant == "overhead" and not off:
            key = "player.attack.greatsword_overhead"
        row = entry(key, f"{item['name']} — {(variant or verb).replace('_', ' ')}" + (" (off hand)" if hand == "left" else ""),
                    "attack", list(dict.fromkeys([item["id"]] + ([off] if off else []))), "player_ordinary", id,
                    [ITEMS, "scripts/archer.gd", "scripts/combat.gd", "scripts/roguelite/weapon_registry.gd"])
        evidence = item["evidence"]
        if historical_only:
            evidence = [source for source in evidence if source["profile"] != "working-tree"]
        row.update(current=item["current"] and not historical_only, source_evidence=evidence)
        if nock > 1:
            row["name"] += f" ({nock} nocked arrows)"
        if verb == "combo":
            row["name"] += " (alternating two-cut combo)"
        if key.endswith("greatsword_overhead"):
            row["capture_kind"] = "player_ability"
            row["capture_id"] = "greatsword_overhead"
            row["notes"] = "Ordinary attack, not a skill; existing spell_rehearsal.py --energy-review covers this exact action."
        entries[key] = row
        if item["current"]:
            target = historical_cases if historical_only else cases
            target.append(dict(id=id, catalog_key=key, main=main or item["id"], off=off, action=verb,
                               variant=variant, hand=hand, portrait=0, skill="", rank="player", charge=charge, nock=nock))

    for item in weapons.values():
        kind = item["kind"]
        if kind == "shield":
            for verb in ("guard", "block"):
                action(item, verb, main="sword_arming", off=item["id"])
            continue
        if kind == "bow":
            action(item, "shoot")
            if not item["id"].startswith("xbow"):
                action(item, "shoot", charge=0.35)
                for nock in (2, 3, 4):
                    action(item, "shoot", nock=nock)
            continue
        if kind == "staff":
            # Starter spells and their real projectile contacts are captured by spell_rehearsal.
            continue
        for variant in VARIANTS:
            action(item, "strike", variant)
        action(item, "combo", "diagonal_left")
        action(item, "strike", "hewing_cut" if item["grip"] == "2h" else "rising_return",
               historical_only=item["id"] == "sword_short")
        action(item, "throw")
        for verb in (("guard", "block") if kind == "dagger" else ("guard", "block", "parry")):
            action(item, verb)
        if item["id"] == "sword_arming":
            action(item, "clash")
    proc_plans = {}
    for profile, text, commit in sources(MODS):
        for id, block, line in definitions(text):
            stats_block = re.search(r'"stats"\s*:\s*\{([^}]+)', block)
            stats = re.findall(r'"([^"]+)"\s*:', stats_block[1]) if stats_block else []
            if not set(stats) & PROC_KEYS and not any(k.startswith(("mark_stacks.", "death_marks.")) for k in stats):
                continue
            key = "player.proc." + id
            row = entries.setdefault(key, entry(key, field(block, "name", id), "proc", [id], "player_proc", id,
                [MODS, "scripts/roguelite/proc_engine.gd", "scripts/roguelite/run_player.gd", "scripts/roguelite/run_director.gd", "scripts/roguelite/proc_fx.gd"]))
            row["current"] |= profile == "working-tree"
            evidence = dict(profile=profile, commit=commit, path=MODS, line=line,
                            ready=not bool(re.search(r'"ready"\s*:\s*false', block)), stats=stats)
            row["source_evidence"].append(evidence)
            if key not in proc_plans or profile == "working-tree":
                callback, activating = proc_trigger(stats)
                proc_plans[key] = dict(catalog_key=key, modifier_id=id, stats=stats,
                    callback=callback, smallest_activating_action=activating,
                    ready=evidence["ready"], source_evidence=evidence,
                    status="needs_real_gameplay_capture" if evidence["ready"] else "catalogued_not_implemented_in_source")
                if not evidence["ready"]:
                    row["notes"] = "Source explicitly marks this upgrade ready:false. Preserve the design record; do not fabricate a performed effect."
    # Revisions with the retired ghost renderer have distinct Fortune styles.
    # Current extra attacks reuse the ordinary weapon/ability captures above.
    for style in (("shaft", "thrown", "fireball", "cinder_lance", "bone_spear", "grave_bloom", "splinter_bolt", "orrery_seed", "sword", "two_hand", "dagger", "unarmed", "shield")
                  if (ROOT / "scripts/roguelite/fortune_strikes.gd").is_file() else ()):
        key = "player.proc.fortune_strikes." + style
        row = entry(key, "Fortune strikes — " + style.replace("_", " "), "proc", ["lucky_single", "lucky_pair", "lucky_triple"],
                    "player_proc", "fortune_strikes." + style, ["scripts/roguelite/fortune_strikes.gd", "scripts/roguelite/proc_engine.gd"])
        row.update(current=True, notes="One/two/three echo tiers share this style; keep beat counts as variants, not camera versions.",
                   source_evidence=[dict(profile="working-tree", path="scripts/roguelite/fortune_strikes.gd", line=93)])
        entries[key] = row
        proc_plans[key] = dict(catalog_key=key, callback="ProcEngine.on_hit -> FortuneStrikes.enqueue/advance/_strike",
                              smallest_activating_action="Equip a lucky tier, land a direct " + style + " hit on a surviving hostile within the active stage.",
                              style=style, tiers=[1, 2, 3], ready=True, status="needs_real_gameplay_capture")
    intrinsic = [
        ("shortbow_heal", "Shortbow hit heal", ["bow_short"], "Arrow._pay_shooter / WarbandBody.heal_from_hit", "Lose health, then land an actual shortbow arrow.", "scripts/arrow.gd"),
        ("knockabout_stagger", "Knockabout stagger", ["club_makeshift", "branch_heavy"], "Combat.stagger_from_damage / blunt_stagger", "Land a real blunt weapon cut on a hostile; retain the seeded stagger reaction.", "scripts/item_passives.gd"),
    ]
    for id, name, owners, callback, activating, path in intrinsic:
        key = "player.proc." + id
        row = entry(key, name, "proc", owners, "player_proc", id, [path, "scripts/combat.gd", "scripts/warband/warband_body.gd"])
        row.update(current=True, source_evidence=[dict(profile="working-tree", path=path)])
        entries[key] = row
        proc_plans[key] = dict(catalog_key=key, callback=callback, smallest_activating_action=activating,
                              ready=True, status="needs_real_gameplay_capture")
    for row in entries.values():
        if not row["current"]:
            row["notes"] += " Historical-only entry; reconstruct only with its recorded source revision."
    return entries, cases, historical_cases, list(proc_plans.values())


def manifest_paths():
    roots = [p for p in (ROOT / ".runtime").iterdir() if p.is_dir() and any(word in p.name for word in
             ("ability", "weapon", "strike", "staff", "spell", "kinetics", "volume", "vfx", "reference", "physics-art"))]
    for base in roots:
        for folder, dirs, files in os.walk(base):
            dirs[:] = [d for d in dirs if d not in (".godot", ".git", "assets", "scripts", "addons", "node_modules")]
            if "manifest.json" in files:
                yield Path(folder) / "manifest.json"


def cohort(path):
    parts = path.relative_to(ROOT).parts
    # Leaf ability IDs, randomized take folders and camera views are not designs.
    base = list(parts[1:-1])
    if base and base[-1] == "manifest.json":
        base.pop()
    base = [part for part in base if not part.startswith("take-")]
    if len(base) > 1:
        base = base[:-1] if base[-1] not in ("before", "after", "shipped", "performance", "exported", "audit", "lens-one", "lens-two", "first-framing") else base
    return "recorded-" + "-".join(base)


def recordings(entries):
    by_id = {r["capture_id"]: r["key"] for r in entries.values() if r["capture_kind"] == "player_ability"}
    candidates, gaps = [], []
    for path in sorted(manifest_paths()):
        data = load(path)
        if not isinstance(data, dict) or "takes" not in data:
            continue
        movie = path.parent / "rehearsal.avi"
        stamp = path.parent / "source.json"
        source = load(stamp) if stamp.is_file() else {}
        for take in data["takes"]:
            id = take.get("id")
            key = by_id.get(id)
            if not key:
                # Armory manifests have only local simulation ticks, not encoded draw landmarks.
                if take.get("main") and take.get("action"):
                    variant = "stab" if take["main"].startswith("dagger") else "diagonal_right"
                    suffix = variant if take["action"] in ("strike", "dual") else take["action"]
                    proposed = "player.attack." + take["main"] + "." + suffix
                    if take.get("hand") == "left":
                        proposed += ".offhand"
                    if proposed in entries:
                        gaps.append(dict(catalog_key=proposed, manifest_path=relative(path), media_path=relative(movie) if movie.is_file() else None,
                                         reason="Armory local ticks/still samples do not establish encoded movie frame intervals."))
                continue
            if not movie.is_file():
                gaps.append(dict(catalog_key=key, manifest_path=relative(path), reason="Retained manifest/stills but no rehearsal.avi motion file."))
                continue
            start = take.get("start_draw", take.get("press_draw"))
            end = take.get("end_draw")
            if start is None or end is None:
                gaps.append(dict(catalog_key=key, manifest_path=relative(path), media_path=relative(movie), reason="No complete draw interval."))
                continue
            calibrated = "draw_offset" in data
            candidates.append(dict(catalog_key=key, source_profile=cohort(path), media_path=relative(movie), manifest_path=relative(path),
                view=take.get("view", "unknown"), start_frame=start, end_frame=end, end_frame_exclusive=end + 1, end_inclusive=True,
                fps=data.get("fps", 60), source_commit=None, source_project=source.get("project"), source_pack=source.get("pack"),
                provenance=relative(stamp) if stamp.is_file() else relative(path), source_stamp=source,
                frame_basis="encoded_movie" if calibrated else "manifest_scene_draw_unverified",
                requires_frame_calibration=not calibrated, draw_offset=data.get("draw_offset"),
                source_identity_status="pck_sha256" if source.get("pck_sha256") else "recording_cohort_not_proven_art_hash",
                design_group_hint=source.get("pck_sha256", cohort(path)),
                notes=("Exact retained manifest interval. Camera-only views are alternatives, not new designs. "
                       + ("Encoded cut-from-black offset is retained." if calibrated else "Scene draw origin has not been calibrated against encoded frames; calibrate before montage extraction.")),
                landmarks={k:v for k,v in take.items() if k.endswith("_draw")}, events=take.get("events", [])))
    for filename in ("ability-performances.json", "ability-energy-review.json"):
        path = ROOT / "media" / filename
        if not path.is_file():
            continue
        data = load(path)
        for chapter in data.get("chapters", []):
            key = by_id.get(chapter["id"])
            if not key:
                continue
            movie = path.parent / data["file"]
            if movie.is_file():
                candidates.append(dict(catalog_key=key, source_profile="published-" + path.stem,
                    media_path=relative(movie), manifest_path=relative(path), view=data.get("view", "energy"),
                    start_frame=chapter["start_frame"], end_frame=chapter["end_frame_exclusive"] - 1,
                    end_frame_exclusive=chapter["end_frame_exclusive"], end_inclusive=True, fps=data["fps"],
                    source_commit=None, source_project=None, source_pack=None, provenance=relative(path),
                    frame_basis="encoded_movie", requires_frame_calibration=False,
                    source_identity_status="published_composite", design_group_hint="published-" + path.stem,
                    notes="Published BEFORE/AFTER comparison composite; not a single source design. Prefer corresponding raw takes for separate versions.",
                    source_stamp={"driver_sha256": chapter.get("driver_sha256"), "receipts": chapter.get("receipts")},
                    landmarks={"press_frame": chapter.get("press_frame"), "replay_frame": chapter.get("replay_frame")}))
            clip = path.parent / chapter.get("file", "")
            if clip.is_file():
                candidates.append(dict(catalog_key=key, source_profile="published-" + path.stem,
                    media_path=relative(clip), manifest_path=relative(path), view=data.get("view", "energy"),
                    start_frame=0, end_frame=chapter["end_frame_exclusive"] - chapter["start_frame"] - 1,
                    end_frame_exclusive=chapter["end_frame_exclusive"] - chapter["start_frame"], end_inclusive=True,
                    fps=data["fps"], source_commit=None, source_project=None, source_pack=None, provenance=relative(path),
                    frame_basis="published_chapter_local", requires_frame_calibration=False,
                    source_identity_status="published_composite", design_group_hint="published-" + path.stem,
                    notes="Per-ID published comparison; local interval derived from the indexed chapter length. Same footage as the complete published reel, not another design."))
    for candidate in candidates:
        candidate["capture_mode"] = "performed_gameplay_comparison" if candidate["source_identity_status"] == "published_composite" else "performed_gameplay"
    # These earlier standalone edits survived without an accompanying manifest.
    # Probe container metadata only; do not infer their source version from a folder name.
    clips = sorted((ROOT / ".runtime/ability-energy/before-clips").glob("*.mp4"))
    def probe_clip(clip):
        result = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0",
            "-show_entries", "stream=nb_frames,avg_frame_rate,r_frame_rate,time_base,duration_ts:format_tags=comment",
            "-of", "json", str(clip)], capture_output=True, text=True, check=True, timeout=10)
        return clip, json.loads(result.stdout)
    with ThreadPoolExecutor(max_workers=6) as workers:
        for clip, evidence in workers.map(probe_clip, clips):
            key = by_id.get(clip.stem)
            if not key:
                continue
            stream = evidence["streams"][0]
            frames = int(stream["nb_frames"])
            rate = Fraction(stream["avg_frame_rate"])
            candidates.append(dict(catalog_key=key, source_profile="retained-ability-energy-before-clips",
                media_path=relative(clip), manifest_path=None, view="original_edit_unverified",
                start_frame=0, end_frame=frames - 1, end_frame_exclusive=frames, end_inclusive=True,
                fps=float(rate), fps_fraction=str(rate), source_commit=None, source_project=None, source_pack=None,
                provenance="ffprobe container metadata: " + relative(clip), probe_evidence=evidence,
                frame_basis="encoded_movie_whole_clip", requires_frame_calibration=False,
                source_identity_status="unidentified_retained_source", capture_mode="retained_motion_unverified_context",
                design_group_hint="retained-ability-energy-before-clips",
                notes="Complete surviving historical clip. No manifest/source stamp; no claim that this folder proves a particular source revision. Non-integral frame rate is retained, not rounded to 60."))
    return candidates, gaps


def inventory():
    entries, cases, historical_cases, proc_plans = catalog()
    candidates, gaps = recordings(entries)
    covered = {r["catalog_key"] for r in candidates if not r.get("requires_frame_calibration")}
    uncovered = [key for key in entries if key not in covered]
    save(WORK / "player_catalog.json", dict(schema=1, entries=list(entries.values()), gaps=gaps))
    save(WORK / "player_candidates.json", dict(schema=1, candidates=candidates))
    save(WORK / "player_capture_plan.json", dict(schema=1, ordinary_cases=cases, historical_ordinary_cases=historical_cases,
        abilities=dict(driver="tools/spell_rehearsal.py", ids=[r["capture_id"] for r in entries.values() if r["capture_kind"] == "player_ability" and r["current"]],
                       command="python tools/spell_rehearsal.py --energy-review --no-sheets --project PROJECT --out OUTPUT"),
        proc_cases=proc_plans, uncovered_catalog_keys=uncovered,
        gaps=gaps, historical_profile_scan="Parent supplied; retain per-entry source_evidence and reconcile source hashes before assigning final versions.",
        historical_preview_policy="When an old controller cannot run, parent may capture that revision's actual presentation entrypoint at authored timing, labelled historical presentation preview; never substitute current shaders or claim gameplay verification.",
        grouping_policy="Views and published re-encodes are alternatives, not versions. No mutable project path or driver hash proves identical historical art.",
        ordinary_command="python tools/attack_history/player_catalog.py capture --project PROJECT --out OUTPUT --ids sword_arming.overhead",
        counts=dict(catalog=len(entries), candidates=len(candidates), ordinary_cases=len(cases), proc_cases=len(proc_plans),
                    current=sum(r["current"] for r in entries.values()), uncovered=len(uncovered),
                    categories=dict(collections.Counter(r["category"] for r in entries.values())))))
    print(json.dumps(dict(catalog=len(entries), candidates=len(candidates), ordinary_cases=len(cases), proc_cases=len(proc_plans), uncovered=len(uncovered))))


def encoded_offset(movie_path, start_draw):
    """Same black-to-picture landmark as spell_rehearsal, bounded to the lead-in."""
    from PIL import Image
    with movie_path.open("rb") as movie:
        header = movie.read(4096)
        if header[:4] != b"RIFF" or header[8:12] != b"AVI ":
            raise ValueError("Expected Godot MJPEG AVI")
        fields = struct.unpack_from("<14I", header, header.index(b"avih") + 8)
        frames = fields[4]
        movie.seek(header.index(b"movi") + 4)
        black = draw = 0
        while draw < min(max(180, start_draw + 8), frames):
            tag, size = struct.unpack("<4sI", movie.read(8))
            if tag not in (b"00db", b"00dc"):
                movie.seek(size + (size & 1), 1)
                continue
            with Image.open(io.BytesIO(movie.read(size))) as image:
                light = image.convert("L").getextrema()[1]
            if light > 12 and black >= 3:
                return draw - start_draw, frames
            black = black + 1 if light <= 12 else 0
            draw += 1
            movie.seek(size & 1, 1)
    raise ValueError("No encoded black-to-picture calibration landmark")


def _ordinary_fixture(source: bytes) -> bytes:
    """Load only the shared stage and the real current player attack fixture."""
    text = source.decode("utf-8")
    functions = list(re.finditer(r"(?m)^func (\w+)\(", text))
    required = {"_make_stage", "_body", "_setup", "_fail", "_born", "_contact",
                "_paid_hit", "_cue", "_step", "_xyz"}
    selected = {match[1] for match in functions if match[1] in required}
    if selected != required:
        raise ValueError("Shared rehearsal stage no longer supplies the ordinary fixture contract")
    parts = [text[:functions[0].start()]]
    for index, match in enumerate(functions):
        if match[1] not in required:
            continue
        end = functions[index + 1].start() if index + 1 < len(functions) else len(text)
        parts.append(text[match.start():end])
    return "".join(parts).encode("utf-8")


def _bootstrap(driver: Path) -> str:
    """Compile historical dependencies only after their native autoload globals exist."""
    return f'''extends SceneTree
func _initialize() -> void:
	call_deferred("_attach_capture")
func _attach_capture() -> void:
	var capture = load({json.dumps(driver.as_posix())})
	if capture == null or not capture.can_instantiate():
		quit(2)
		return
	call_deferred("set_script", capture)
	call_deferred("_initialize")
'''


def capture(args):
    sys.path.insert(0, str(ROOT / "tools"))
    from run_tests import engine_path
    pack = args.pack.resolve(strict=True) if args.pack else None
    project = None if pack else args.project.resolve(strict=True)
    pack_hash = None
    if pack:
        with pack.open("rb") as stream:
            pack_hash = hashlib.file_digest(stream, "sha256").hexdigest()
    capture_plan = load(WORK / "player_capture_plan.json")
    plan = capture_plan["ordinary_cases"]
    ids = args.ids or os.environ.get("IRONWOOD_ATTACK_IDS", "")
    chosen = ids.split(",") if ids else [c["id"] for c in plan]
    lookup = {c["id"]: c for c in plan}
    if ids and project != ROOT:
        lookup.update((c["id"], c) for c in capture_plan.get("historical_ordinary_cases", []))
    if len(chosen) != len(set(chosen)) or any(id not in lookup for id in chosen):
        raise SystemExit("Unknown or repeated ordinary attack IDs")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    batch = Path(tempfile.mkdtemp(prefix="player-", dir=out))
    engine = Path(args.engine or engine_path()).resolve()
    if engine.name.endswith("_console.exe"):
        renderer = engine.with_name(engine.name.removesuffix("_console.exe") + ".exe")
        if renderer.is_file():
            engine = renderer
    def fixture_file(name):
        path = "tools/" + name
        if args.fixture_ref:
            return subprocess.check_output(["git", "show", f"{args.fixture_ref}:{path}"], cwd=ROOT)
        return (ROOT / path).read_bytes()

    wrapper = fixture_file("attack_history/player_capture.gd").decode("utf-8")
    base_source = fixture_file("armory_rehearsal.gd")
    base = _ordinary_fixture(base_source)
    helper = fixture_file("proc_rehearsal.gd") if b'preload("proc_rehearsal.gd")' in base else None
    if not 1 <= args.batch_size <= 8:
        raise SystemExit("--batch-size must be between 1 and 8")
    for begin in range(0, len(chosen), args.batch_size):
        selected = chosen[begin:begin + args.batch_size]
        dest = batch / f"batch-{begin // args.batch_size + 1:03d}"
        dest.mkdir()
        with tempfile.TemporaryDirectory(prefix="blood-player-archive-") as sandbox:
            temp = Path(sandbox)
            runtime = temp if pack else project
            fixture = temp / "armory_rehearsal.gd"
            fixture.write_bytes(base)
            if helper is not None:
                (temp / "proc_rehearsal.gd").write_bytes(helper)
            driver = temp / "player_capture.gd"
            driver.write_text(wrapper.replace('"res://tools/armory_rehearsal.gd"', json.dumps(fixture.as_posix())), encoding="utf-8")
            bootstrap = temp / "bootstrap.gd"
            bootstrap.write_text(_bootstrap(driver), encoding="utf-8")
            plan_path = temp / "plan.json"
            save(plan_path, [lookup[id] for id in selected])
            env = os.environ.copy()
            env.update(APPDATA=sandbox, LOCALAPPDATA=sandbox, XDG_DATA_HOME=sandbox, XDG_CONFIG_HOME=sandbox,
                       XDG_CACHE_HOME=sandbox, HOME=sandbox, IRONWOOD_MOUSE_CAPTURE="0", ARMORY_PROFILE=sandbox,
                       ARMORY_OUT=str(dest), IRONWOOD_ATTACK_PLAN=str(plan_path), IRONWOOD_ATTACK_IDS=",".join(selected))
            save(dest / "source.json", dict(project=str(project) if project else None,
                pack=str(pack) if pack else None, pck_sha256=pack_hash, profile=args.profile, ids=selected,
                driver_sha256=hashlib.sha256(wrapper.encode()).hexdigest(), fixture_sha256=hashlib.sha256(base).hexdigest(),
                fixture_source_sha256=hashlib.sha256(base_source).hexdigest(), fixture_adapter="native_ordinary_stage",
                bootstrap="deferred_native_autoloads",
                driver="tools/attack_history/player_capture.gd", fixture="tools/armory_rehearsal.gd"))
            command = [str(engine), "--path", str(runtime), "--windowed", "--resolution", args.size,
                       "--fixed-fps", "60", "--disable-vsync", "--script", str(bootstrap),
                       "--write-movie", str(dest / "rehearsal.avi")]
            if pack:
                command += ["--main-pack", str(pack)]
            command += ["--", "--no-mouse-capture"]
            with (dest / "godot.log").open("wb") as log:
                result = run_renderer(command, cwd=runtime, env=env, log=log, timeout=max(180, len(selected) * 30))
            log = (dest / "godot.log").read_text(encoding="utf-8", errors="replace")
            if result.returncode or "PLAYER_ATTACK_OK" not in log or "ERROR:" in log:
                raise SystemExit(f"Actual attack capture failed: {dest / 'godot.log'}")
            manifest = load(dest / "manifest.json")
            takes = manifest["takes"]
            if [take["id"] for take in takes] != selected:
                raise ValueError(f"Incomplete batch: {dest}")
            offset, frames = encoded_offset(dest / "rehearsal.avi", takes[0]["start_draw"])
            previous_end = -1
            for take in takes:
                for obj in [take, *take["events"]]:
                    for key in obj:
                        if key == "draw" or key.endswith("_draw"):
                            obj[key] += offset
                if not previous_end < take["start_draw"] < take["press_draw"] <= take["action_end_draw"] < take["end_draw"] < frames:
                    raise ValueError(f"Invalid encoded bounds: {dest}/{take['id']}")
                previous_end = take["end_draw"]
                take.update(start_frame=take["start_draw"], end_frame_exclusive=take["end_draw"] + 1)
            manifest.update(draw_offset=offset, movie_frames=frames,
                            media_path=relative(dest / "rehearsal.avi"),
                            frame_convention="zero-based inclusive draw in shared batch movie; end_frame_exclusive supplied")
            save(dest / "manifest.json", manifest)
            for take in takes:
                case_dir = dest / "cases" / take["id"]
                save(case_dir / "manifest.json", dict(manifest, takes=[take],
                     batch_manifest=relative(dest / "manifest.json"), source_manifest=relative(dest / "source.json")))
        print(dest, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("inventory")
    cap = commands.add_parser("capture")
    cap.add_argument("--ids", default="")
    source = cap.add_mutually_exclusive_group()
    source.add_argument("--project", type=Path, default=ROOT)
    source.add_argument("--pack", type=Path)
    cap.add_argument("--profile", default="")
    cap.add_argument("--fixture-ref", help="read the capture stage and driver from a Git revision compatible with an archived build")
    cap.add_argument("--out", type=Path, default=ROOT / ".runtime/attack-history-review/captures/player")
    cap.add_argument("--engine")
    cap.add_argument("--size", default="1280x720")
    cap.add_argument("--batch-size", type=int, default=8, help="cases per isolated engine launch, 1..8")
    args = parser.parse_args()
    inventory() if args.command == "inventory" else capture(args)


if __name__ == "__main__":
    main()
