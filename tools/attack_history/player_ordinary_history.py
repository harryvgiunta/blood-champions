"""Read-only historical ordinary PLAYER plan. Never launches an ordinary attack.

`metadata` reads native constants and GDSC methods headlessly; `plan` groups selected
player pose/clip evidence, retaining controller/support uncertainty separately.
No enemy body presenter is used as evidence for a player's pose.
"""
from __future__ import annotations
import argparse
import collections
from functools import lru_cache
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from player_catalog import ROOT, WORK, load, save, relative, definitions, field
from legacy_spell_archive import matrix
from visual_fingerprints import functions, normalized, constant_ids, checksum

META = WORK / "player_ordinary_metadata"
ARCHER = "scripts/archer.gd"
BODY = "scripts/warband/warband_body.gd"
COMBAT = "scripts/combat.gd"
BASE_POSE = ["_melee_clip_for", "_melee_clip_time", "_apply_melee_swing_path", "_compose_authored",
             "_capture_strike_stance", "_drive_strike_stance", "_duration_for", "_advance_melee_step",
             "melee_seconds", "melee_progress_for", "variant_attack_rate"]
STYLE_POSE = {
    "diagonal_left": ["_apply_diagonal_arm_path", "_diagonal_swing_timeline"],
    "diagonal_right": ["_apply_diagonal_arm_path", "_diagonal_swing_timeline"],
    "stab": ["_aim_thrust", "_pose_short_thrust", "_pose_heavy_thrust", "_pose_staff_thrust"],
    "overhead": ["_high_chop_time", "chop_flight_window", "chop_clock"],
    "rising_return": ["_return_timeline", "_apply_diagonal_arm_path"],
    "hewing_cut": ["_return_timeline", "_apply_diagonal_arm_path"],
}


def read_source(profile, path, cache):
    if profile.get("kind") == "git":
        key = (profile["commit"], path)
        if key not in cache:
            result = subprocess.run(["git", "show", profile["commit"] + ":" + path], cwd=ROOT, capture_output=True, encoding="utf-8")
            cache[key] = result.stdout if result.returncode == 0 else ""
        return cache[key]
    if profile.get("project_path"):
        target = ROOT / profile["project_path"] / path
        return target.read_text(encoding="utf-8") if target.is_file() else ""
    return ""


def metadata():
    _, profiles, _ = matrix()
    sys.path.insert(0, str(ROOT / "tools"))
    from run_tests import engine_path
    META.mkdir(parents=True, exist_ok=True)
    seen = {}
    for key, profile in profiles.items():
        if not profile.get("pack_path"):
            continue
        sha = profile.get("pck_sha256")
        if sha in seen:
            continue
        output = META / (key + ".json")
        if output.is_file():
            seen[sha] = relative(output)
            continue
        with tempfile.TemporaryDirectory(prefix="player-native-metadata-") as sandbox:
            temp = Path(sandbox)
            base = temp / "enemy_capture.gd"
            base.write_bytes((ROOT / "tools/attack_history/enemy_capture.gd").read_bytes())
            driver = temp / "player_ordinary_metadata.gd"
            text = (ROOT / "tools/attack_history/player_ordinary_metadata.gd").read_text(encoding="utf-8")
            driver.write_text(text.replace('"res://tools/attack_history/enemy_capture.gd"', json.dumps(base.as_posix())), encoding="utf-8")
            env = os.environ.copy()
            env.update({name: sandbox for name in ("APPDATA", "LOCALAPPDATA", "HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME")})
            env["IRONWOOD_PLAYER_METADATA_OUT"] = str(output)
            with (META / (key + ".log")).open("wb") as log:
                result = subprocess.run([engine_path(), "--headless", "--path", sandbox, "--main-pack", str((ROOT / profile["pack_path"]).resolve()),
                    "--script", str(driver)], env=env, stdout=log, stderr=subprocess.STDOUT, timeout=30)
            if result.returncode or not output.is_file():
                raise RuntimeError("Native player metadata failed: " + key)
        seen[sha] = relative(output)
        print("PLAYER_ORDINARY_METADATA", key, flush=True)
    save(META / "pack_hashes.json", dict(schema=1, records=seen))


def text_declarations(source):
    lines = source.splitlines()
    out = {}
    for index, line in enumerate(lines):
        match = re.match(r"(?:static )?(?:const|var) (\w+)", line)
        if not match:
            continue
        end = index + 1
        while end < len(lines) and (not lines[end].strip() or lines[end][0].isspace() or lines[end].strip() in ("}", "]")):
            end += 1
        out[match[1]] = normalized("\n".join(lines[index:end]))
    return out


@lru_cache(maxsize=2048)
def source_closure(source, roots):
    methods, declarations = functions(source), text_declarations(source)
    selected, pending = {}, list(roots)
    while pending:
        name = pending.pop()
        if name in selected:
            continue
        body = methods.get(name, declarations.get(name))
        if body is None:
            continue
        selected[name] = hashlib.sha256(normalized(body).encode()).hexdigest()
        words = set(re.findall(r"\b[A-Za-z_]\w*\b", body))
        pending.extend((words & (methods.keys() | declarations.keys())) - selected.keys())
    return selected


def lexical_closure(lexical, roots):
    methods, declarations = lexical.get("methods", {}), lexical.get("declarations", {})
    selected, pending = {}, list(roots)
    while pending:
        name = pending.pop()
        if name in selected:
            continue
        rows = methods.get(name, declarations.get(name))
        if rows is None:
            continue
        selected[name] = [row["sha256"] for row in rows]
        referenced = {word for row in rows for word in row.get("identifiers", [])}
        pending.extend((referenced & (methods.keys() | declarations.keys())) - selected.keys())
    return selected


def roots_for(case):
    verb, style = case["action"], case.get("variant", "")
    if verb == "shoot":
        rig = ["_update_bow_pose", "_archery_stance_yaw", "_pose_bow", "_apply_nock_stack", "_repeater_pose", "release_string"]
    elif verb == "throw":
        rig = ["_pose_throw_kit", "throw_visual_basis", "get_throw_origin", "release_throw", "_clear_heavy_throw_return"]
    elif verb in ("guard", "block", "parry", "clash"):
        rig = ["_pose_two_hand_guard", "_pose_one_hand_guard", "_pose_staff_guard", "set_blocking", "face_block"]
    else:
        rig = BASE_POSE + STYLE_POSE.get(style, [])
    body = ["_pose_now", "_pose_tick", "_ingest_pose"]
    combat = ["spawn_impact"] if verb in ("block", "parry", "clash") else []
    if style == "overhead" and case["main"] in ("sword_great", "branch_heavy"):
        combat += ["strike_lift", "after_strike_move"]
        rig += ["is_heavy_overhead", "is_greatsword_overhead"]
    return {ARCHER: rig, BODY: body, COMBAT: combat}


def profile_data(key, profile, cache, pack_metadata):
    if profile.get("pack_path"):
        path = pack_metadata.get(profile.get("pck_sha256"))
        if not path:
            return {"status": "native_metadata_missing", "evidence": None}
        data = load(ROOT / path)
        scripts = data["scripts"]
        rig = scripts.get(ARCHER, {})
        items = scripts.get("scripts/player_state.gd", {}).get("constants", {}).get("ITEMS", {})
        methods = {name: {row["name"] for row in value.get("methods", [])} for name, value in scripts.items()}
        actor_path = WORK / "enemy_archive_metadata" / (key + "-actor-profile.json")
        actor = {}
        if actor_path.is_file():
            strings = load(actor_path).get("scripts", {})
            if strings:
                actor = json.loads(next(iter(strings.values())))
        return dict(status="native_packed_metadata", scripts=scripts, items=items, methods=methods,
                    variants=rig.get("constants", {}).get("MELEE_VARIANTS", []),
                    constants=rig.get("constants", {}), actor_profile=actor, evidence=path)
    sources = {path: read_source(profile, path, cache) for path in (ARCHER, BODY, COMBAT, "scripts/player_state.gd")}
    items = {}
    for id, block, line in definitions(sources["scripts/player_state.gd"], keyed=True):
        kind = field(block, "kind")
        if kind not in ("bow", "sword", "dagger", "staff", "shield"):
            continue
        index = re.search(r'"index"\s*:\s*(\d+)', block)
        items[id] = dict(kind=kind, grip=field(block, "grip"), category=field(block, "category"),
                         index=int(index[1]) if index else None, source_line=line)
    actor = {}
    actor_text = read_source(profile, "assets/characters/ironwood_ranger.json", cache)
    if actor_text:
        actor = json.loads(actor_text)
    methods = {path: set(functions(text)) for path, text in sources.items()}
    return dict(status="native_source", sources=sources, items=items, methods=methods,
                variants=sorted(constant_ids(sources[ARCHER], "MELEE_VARIANTS")), constants={}, actor_profile=actor,
                evidence=profile.get("project_path") or "git:" + str(profile.get("commit")))


def support(case, data):
    if data["status"] == "native_metadata_missing":
        return "unresolved_native_capabilities", "Packed player methods/constants have not been read."
    main, off = case["main"], case.get("off", "")
    if main not in data["items"] or (off and off not in data["items"]):
        return "absent_native_weapon", "Requested main/off item does not exist in the selected native PlayerState.ITEMS."
    verb, variant = case["action"], case.get("variant", "")
    methods = data["methods"]
    if verb in ("strike", "combo"):
        if "begin_melee" not in methods.get(COMBAT, set()):
            return "absent_native_action_api", "Native Combat has no begin_melee; never substitute a VFX or another attack."
        if main == "sword_short" and variant == "rising_return" and "is_one_hand_shortsword" in methods.get(ARCHER, set()):
            return "absent_native_cut", "The native shortsword keeps its alternating diagonals on Shift."
        if variant not in data["variants"]:
            if variant not in ("rising_return", "hewing_cut") or "player_technique" not in methods.get(ARCHER, set()):
                return "absent_native_cut", "Requested cut is not in native MELEE_VARIANTS and the native technique selector is unavailable. Invalid strings may silently fall back to overhead: forbidden."
            if data["status"] == "native_source":
                gate = functions(data["sources"][COMBAT]).get("begin_melee", "")
                fixed = re.search(r"if variant not in \[([^]]+)\]", gate)
                if fixed and variant not in re.findall(r'"([^\"]+)"', fixed[1]):
                    return "absent_native_cut", "Native Combat's explicit accepted-variant gate rejects this newer technique."
        return "declared_native_cut", "Validate native acceptance and observed selected variant on an equipped grounded player; never accept overhead fallback."
    if verb == "shoot":
        if "begin_draw" not in methods.get(COMBAT, set()):
            return "absent_native_action_api", "Native Combat has no draw input."
        if int(case.get("nock", 1)) > 1 and "stack_nock" not in methods.get(BODY, set()):
            return "absent_native_nock_action", "Native player body has no stacked-nock input; do not show an ordinary single shot as this action."
        maximum = data.get("constants", {}).get("MAX_NOCK_STACK")
        if maximum is None and data["status"] == "native_source":
            match = re.search(r"const MAX_NOCK_STACK\s*:?=\s*(\d+)", data["sources"][ARCHER])
            maximum = int(match[1]) if match else None
        if maximum is not None and int(case.get("nock", 1)) > int(maximum) + 1:
            return "absent_native_nock_capacity", "Requested shaft count exceeds the native maximum; never substitute a smaller fan."
    if verb == "throw" and "begin_throw" not in methods.get(COMBAT, set()):
        return "absent_native_action_api", "Native Combat has no throw input."
    if verb in ("guard", "block", "parry") and "set_block" not in methods.get(BODY, set()):
        return "absent_native_action_api", "Native WarbandBody has no guard input."
    return "declared_native_action", "Equipment-specific runtime gates and actual action/defense receipts remain mandatory."


def plan():
    matrix_data, profiles, _ = matrix()
    capture_plan = load(WORK / "player_capture_plan.json")
    cases = capture_plan["ordinary_cases"]
    historical_cases = capture_plan.get("historical_ordinary_cases", [])
    native_cases = cases + historical_cases
    pack_index = load(META / "pack_hashes.json")["records"] if (META / "pack_hashes.json").is_file() else {}
    cache, components, profile_records, obligations, absent = {}, {}, {}, [], []
    exact_groups = load(WORK / "legacy_spell_source_equivalence.json")["groups"]
    exact = {key: group["key"] for group in exact_groups for key in group["profiles"]}
    for key, profile in profiles.items():
        if profile.get("unavailable_reason"):
            profile_records[key] = dict(status="unreconstructable", reason=profile["unavailable_reason"], evidence=profile.get("source_asset_links"))
            continue
        data = profile_data(key, profile, cache, pack_index)
        profile_records[key] = dict(status=data["status"], evidence=data.get("evidence"), project=profile.get("project_path"), pack=profile.get("pack_path"),
            commit=profile.get("commit"), native_items=sorted(data.get("items", {})), native_variants=data.get("variants", []),
            exact_native_closure=exact.get(key), player_body_evidence="WarbandBody only; clone/watchers' presenter hashes never substituted")
        for case in native_cases:
            status, reason = support(case, data)
            base = dict(catalog_key=case["catalog_key"], capture_id=case["id"], profile=key, status=status, reason=reason)
            if status.startswith("absent_") or status == "unresolved_native_capabilities":
                absent.append(base)
                continue
            selected = {}
            for path, roots in roots_for(case).items():
                if data["status"] == "native_packed_metadata":
                    selected[path] = lexical_closure(data["scripts"].get(path, {}).get("lexical", {}), roots)
                else:
                    selected[path] = source_closure(data["sources"].get(path, ""), tuple(roots))
            actor = data["actor_profile"]
            actor_fields = {name: actor.get(name) for name in ("palms", "sword_grip", "sword_axes", "bow_anchor", "rest_height")}
            library = matrix_data["base_animation_libraries"].get(profile.get("base_motion_library"), {})
            available_clips = library.get("members", {})
            clip_names = set()
            for info in actor.get("clips", {}).values():
                if isinstance(info, dict) and info.get("name"):
                    name = info["name"]
                    if (case["action"] == "shoot" and name.startswith("Bow_")) or (case["action"] == "throw" and "Throw" in name) or (case["action"] in ("guard", "block", "parry") and "Block" in name) or (case["action"] not in ("shoot", "throw", "guard", "block", "parry") and any(word in name for word in ("Overhead", "Stab", "Chop"))):
                        clip_names.add(name)
            for name in ("Sword_Shoulder_Chop", "Sword_High_Chop"):
                if case.get("variant") == "overhead" and name in available_clips:
                    clip_names.add(name)
            clips = {name: available_clips.get(name, {"status": "native_clip_hash_unresolved"}) for name in sorted(clip_names)}
            actor_fields["selected_clip_metadata"] = {key: value for key, value in actor.get("clips", {}).items() if isinstance(value, dict) and value.get("name") in clip_names}
            component = dict(selected_player_methods=selected, actor_profile=actor_fields, authored_clips=clips,
                item={name:{key:data["items"][name].get(key) for key in ("kind", "grip", "category", "index", "skin", "style")} for name in [case["main"]] + ([case["off"]] if case.get("off") else [])},
                source_kind=data["status"], input=dict(action=case["action"], variant=case.get("variant"), hand=case.get("hand"), charge=case.get("charge"), nock=case.get("nock")))
            signature = checksum(component)
            components.setdefault(signature, component)
            obligations.append(dict(base, selected_pose_fingerprint=signature,
                scope="Selected player pose/clip evidence; not a whole-controller design hash and not complete gameplay equivalence.",
                unresolved=["Caller routing, mutable pose state, external helper/resource dependencies and player movement hooks still require native performed capture unless exact native closure equality also holds."],
                exact_native_closure=exact.get(key)))
    groups = collections.defaultdict(list)
    for row in obligations:
        # Equality of the full transitive native closure is safe; a changed whole
        # controller is NOT declared another design. Selected evidence remains
        # visible to the parent for per-action refinement and capture review.
        key = (row["catalog_key"], row["exact_native_closure"] or row["profile"])
        groups[key].append(row)
    tasks = []
    for (catalog_key, signature), rows in groups.items():
        def score(row):
            p = profile_records[row["profile"]]
            return (bool(p.get("project") or p.get("pack")), bool(p.get("project")), row["profile"])
        representative = max(rows, key=score)
        p = profile_records[representative["profile"]]
        tasks.append(dict(catalog_key=catalog_key, capture_id=representative["capture_id"], representative_profile=representative["profile"],
            project=p.get("project"), pack=p.get("pack"), commit=p.get("commit"), equivalent_profiles=[r["profile"] for r in rows],
            equality_basis="exact native player resource closure or exact PCK SHA; source differences remain unresolved, not automatically unique artwork",
            selected_pose_fingerprints=sorted({r["selected_pose_fingerprint"] for r in rows}),
            status="parent_owned_native_capture_or_further_per_action_equivalence_review", requires_native_variant_receipt=True))
    evidence_groups = collections.defaultdict(list)
    for row in obligations:
        evidence_groups[(row["catalog_key"], row["selected_pose_fingerprint"])].append(row["profile"])
    report = dict(schema=1, profiles=profile_records, current_case_specs=cases, historical_case_specs=historical_cases,
        tasks=tasks, per_action_evidence=obligations,
        components=components, unsupported=absent,
        selected_evidence_groups=[dict(catalog_key=key, fingerprint=fp, profiles=members) for (key, fp), members in sorted(evidence_groups.items())],
        policy={"whole_controller_change_is_not_new_art":True,"enemy_presenter_reused":False,"ordinary_capture_launched":False,
                "native_fallback_for_unknown_cut":"FORBIDDEN: assert selected native variant matches requested variant after acceptance",
                "positive_alias_proof":relative(WORK / "legacy_spell_source_equivalence.json"),
                "selected_method_equality_limit":"Methods/declarations/player clip fingerprints narrow review, but missing routing/external dependencies are not promoted to complete equality."},
        counts=dict(profiles=len(profile_records), current_actions=len(cases), native_requests=len(obligations), unsupported=len(absent),
                    exact_source_action_groups=len(tasks), selected_pose_evidence_groups=len({(r["catalog_key"],r["selected_pose_fingerprint"]) for r in obligations})))
    save(WORK / "player_archive_ordinary_history.json", report)
    print(json.dumps(report["counts"]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("metadata", "plan"))
    args = parser.parse_args()
    metadata() if args.command == "metadata" else plan()


if __name__ == "__main__":
    main()
