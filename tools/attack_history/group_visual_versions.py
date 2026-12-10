#!/usr/bin/env python3
"""Group historical presentation evidence without changing the capture inventory.

Reads source_profiles/player_catalog/enemy_catalog; writes visual_version_groups.json.
Resource member hashes come from a minimal, isolated Godot metadata reader. Whole-bank
file hashes are fetch evidence only, never per-ability version keys. No scenes, imports,
controllers, render captures, or original project writes are performed.
"""
from __future__ import annotations
import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from visual_fingerprints import action_matches, art_closure, constant_ids, functions, glb_animations, normalized, palette_entries

BANKS = ("assets/vfx/action_ink.res", "assets/vfx/cast_meshes.res", "assets/characters/action_performances.res")
RANGER = "assets/characters/ironwood_ranger.glb"
READER = Path(__file__).with_name("fingerprint_resources.gd")
SCRIPT_SUFFIXES = {".gd", ".gdshader", ".shader"}
# These are visual delivery/animation/cue owners, not UI, networking, savegame,
# progression or arbitrary gameplay files from a broad repository commit.
VISUAL_NAMES = {
    "ability_fx", "ability_runner", "staff_ink", "spell_projectile", "arrow", "arrow_streak",
    "archer", "sword", "fire_ray", "fire_fx", "geo", "blood_fx", "blood_surface",
    "blood_palette", "blood_profile_data", "blood_profile_measure", "blood_field",
    "enemy", "wolf_visual", "devil_visual", "devil_mob_visual", "forest_mob_visual",
    "cinder_devil_visual", "ranger_clone", "ranger_clone_visual", "delve_devil",
    "blood_spawn", "blood_spawn_visual", "blood_spawn_fx", "blood_spawn_brood", "blood_spawn_rupture",
    "brood_matriarch", "brood_matriarch_visual", "brood_matriarch_fx", "bestiary_wildkin", "wildkin_visual",
    "elite_rites", "elite_rite_fx", "elite_rite_visual", "demon_fire", "watcher_caster",
    "watcher_archer", "cage_watcher", "proc_fx", "fortune_strikes", "warband_abilities", "warband_body",
}
EXCLUDED_COMPONENTS = {"ui", "audio", "net", "network", "world"}
RESOURCE_REF = re.compile(r'''["'](res://[^"'\n]+)["']''')
STRING = re.compile(r'''["']([^"'\n]+)["']''')


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def signature(value) -> str:
    return sha(json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode())


def is_visual(path: str) -> bool:
    p = Path(path)
    if p.suffix not in SCRIPT_SUFFIXES:
        return False
    if any(part in EXCLUDED_COMPONENTS for part in p.parts):
        return False
    return (path.startswith(("scripts/vfx/", "shaders/")) or p.stem in VISUAL_NAMES
            or (path.startswith("scripts/roguelite/") and any(token in p.stem for token in ("elite", "blood_spawn", "brood", "proc_fx"))))


def file_evidence(path: Path, root: Path):
    resolved = path.resolve()
    if not resolved.is_relative_to(root):
        return {"status": "external_link_not_read", "path": str(path), "resolved_path": str(resolved)}
    if not path.is_file():
        return {"status": "absent", "path": str(path)}
    data = path.read_bytes()
    return {"status": "available", "path": path.relative_to(root).as_posix(),
            "resolved_path": resolved.relative_to(root).as_posix(), "bytes": len(data), "sha256": sha(data)}, data


class Grouper:
    def __init__(self, root: Path, engine: Path, work: Path):
        self.root, self.engine, self.work = root, engine, work
        self.profiles = json.loads((work / "source_profiles.json").read_text(encoding="utf-8"))["profiles"]
        self.catalog = []
        for name in ("player_catalog.json", "enemy_catalog.json"):
            path = work / name
            if path.is_file():
                self.catalog.extend(json.loads(path.read_text(encoding="utf-8"))["entries"])
        self.source_states = {}
        self.bank_blobs = {}
        self.bank_dumps = {}
        self.errors = []
        self.git_blobs = {}
        self.godot_runs = []
        self.script_sets = {}
        self.designs = {}
        self.motions = {}
        self.motion_libraries = {}
        self.art_analysis = {}
        self.profile_sets = {}
        self.asset_paths = sorted({p for profile in self.profiles
            for p in profile.get("source_files", profile.get("source_blob_oids", {}))
            if p.startswith("assets/vfx/") and Path(p).suffix in {".glb", ".png"}})
        self.scope_paths = sorted({p for profile in self.profiles
            for p in profile.get("source_files", profile.get("source_blob_oids", {}))
            if is_visual(p) or (p.endswith(".gd") and "performance" in Path(p).stem)})
        # Definitions are indexed independently of their containing all-ability table.
        self.scope_paths += ["scripts/ability_rules.gd"]

    def git(self, *args):
        run = subprocess.run(["git", "-C", str(self.root), *args], capture_output=True, timeout=30)
        if run.returncode:
            raise RuntimeError(run.stderr.decode(errors="replace"))
        return run.stdout

    def collect(self):
        objects = set()
        for profile in self.profiles:
            kind = profile["kind"]
            if kind not in {"working_tree", "saved_project", "git", "pack"}:
                continue
            state = {"profile": profile["key"], "kind": kind, "commit": profile.get("commit"),
                "script_hashes": {}, "script_text": {}, "bank_sources": {}, "asset_hashes": {},
                "project_path": profile.get("project_path"),
                "source_asset_links": profile.get("source_asset_links", []), "unresolved": []}
            self.source_states[profile["key"]] = state
            if kind == "git":
                tree = profile["source_blob_oids"].copy()
                # The original inventory intentionally scoped VFX, not character banks.
                extra = self.git("ls-tree", "-r", profile["commit"], "--", *BANKS, RANGER).decode()
                for line in extra.splitlines():
                    header, path = line.split("\t", 1)
                    tree[path] = header.split()[2]
                state["ranger_oid"] = tree.get(RANGER)
                state["git_paths"] = {p: oid for p, oid in tree.items() if p in self.scope_paths or p in BANKS or p in self.asset_paths}
                objects.update(state["git_paths"].values())
            elif kind in {"working_tree", "saved_project"}:
                project = self.root / profile["project_path"]
                for relative in self.scope_paths:
                    result = file_evidence(project / relative, self.root)
                    if isinstance(result, tuple):
                        evidence, data = result
                        state["script_hashes"][relative] = evidence["sha256"]
                        state["script_text"][relative] = data.decode("utf-8-sig", errors="replace")
                for relative in self.asset_paths:
                    result = file_evidence(project / relative, self.root)
                    if isinstance(result, tuple):
                        state["asset_hashes"][relative] = result[0]["sha256"]
                for relative in BANKS:
                    result = file_evidence(project / relative, self.root)
                    if isinstance(result, tuple):
                        evidence, data = result
                        self.bank_blobs.setdefault(evidence["sha256"], data)
                        state["bank_sources"][relative] = evidence
                    else:
                        state["bank_sources"][relative] = result
            else:
                state["pack_path"] = profile["pack_path"]
                state["pack_sha256"] = profile["pck_sha256"]
        # One cat-file process; identical Git blobs are read once across every revision.
        if objects:
            process = subprocess.Popen(["git", "-C", str(self.root), "cat-file", "--batch"],
                                       stdin=subprocess.PIPE, stdout=subprocess.PIPE)
            try:
                for oid in sorted(objects):
                    process.stdin.write((oid + "\n").encode())
                    process.stdin.flush()
                    header = process.stdout.readline().decode().split()
                    if len(header) != 3 or header[1] != "blob":
                        raise RuntimeError("Unavailable Git blob: " + oid)
                    data = process.stdout.read(int(header[2]))
                    process.stdout.read(1)
                    self.git_blobs[oid] = data
            finally:
                process.stdin.close()
                process.wait(timeout=10)
        for state in self.source_states.values():
            for relative, oid in state.pop("git_paths", {}).items():
                data = self.git_blobs[oid]
                checksum = sha(data)
                if relative in BANKS:
                    self.bank_blobs.setdefault(checksum, data)
                    state["bank_sources"][relative] = {"status": "available", "git_blob_oid": oid,
                        "commit": state["commit"], "path": relative, "sha256": checksum, "bytes": len(data)}
                elif relative in self.asset_paths:
                    state["asset_hashes"][relative] = checksum
                else:
                    state["script_hashes"][relative] = checksum
                    state["script_text"][relative] = data.decode("utf-8-sig", errors="replace")
            for relative in BANKS:
                state["bank_sources"].setdefault(relative, {"status": "absent"})

    def collect_motion(self):
        git_motion = {}
        for state in self.source_states.values():
            data = None
            evidence = None
            if state.get("project_path"):
                found = file_evidence(self.root / state["project_path"] / RANGER, self.root)
                if isinstance(found, tuple):
                    evidence, data = found
            elif state.get("ranger_oid"):
                oid = state["ranger_oid"]
                if oid in git_motion:
                    state["base_motion_library"] = git_motion[oid]
                    state["base_motion_evidence"] = {"git_blob_oid": oid, "path": RANGER}
                    continue
                data = self.git("cat-file", "blob", oid)
                evidence = {"git_blob_oid": oid, "path": RANGER, "sha256": sha(data)}
            if data is None:
                continue
            checksum = evidence["sha256"]
            if checksum not in self.motion_libraries:
                try:
                    self.motion_libraries[checksum] = glb_animations(data)
                except (ValueError, KeyError, IndexError) as exc:
                    self.motion_libraries[checksum] = {"status": "unresolved", "members": {}, "error": str(exc)}
                    self.errors.append({"profile": state["profile"], "resource": RANGER, "error": str(exc)})
            state["base_motion_library"] = checksum
            state["base_motion_evidence"] = evidence
            if state.get("ranger_oid"):
                git_motion[state["ranger_oid"]] = checksum

    def dump(self, scratch: Path, request, label: str):
        input_path, output_path = scratch / "request.json", scratch / "response.json"
        input_path.write_text(json.dumps(request), encoding="utf-8")
        if output_path.exists():
            output_path.unlink()
        env = os.environ.copy()
        for key in ("APPDATA", "LOCALAPPDATA", "HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
            env[key] = str(scratch / "profile")
        command = [str(self.engine), "--headless", "--path", str(scratch), "--audio-driver", "Dummy",
                   "--script", str(READER.resolve()), "--", str(input_path), str(output_path)]
        run = subprocess.run(command, env=env, capture_output=True, text=True, timeout=45)
        self.godot_runs.append({"label": label, "exit_code": run.returncode,
                               "stdout": run.stdout.strip(), "stderr": run.stderr.strip()})
        if not output_path.is_file():
            raise RuntimeError("Metadata reader did not produce output: " + run.stderr + run.stdout)
        result = json.loads(output_path.read_text(encoding="utf-8"))
        self.errors.extend({"profile": label, "error": message} for message in result.get("failures", []))
        return result

    def inspect_banks(self, scratch: Path):
        # Content-addressed copies of only the requested banks, not projects.
        requests = []
        for checksum, data in sorted(self.bank_blobs.items()):
            path = scratch / (checksum + ".res")
            path.write_bytes(data)
            requests.append({"key": checksum, "path": path.as_posix()})
        if requests:
            self.bank_dumps.update(self.dump(scratch, {"banks": requests}, "unique_source_and_git_banks")["banks"])
        for state in self.source_states.values():
            if state["kind"] != "pack":
                continue
            # One fresh process per pack prevents absent resources falling through to
            # previously mounted packs. The empty private project has no game autoloads.
            result = self.dump(scratch, {"pack": str(self.root / state["pack_path"]),
                "banks": [{"key": p, "path": "res://" + p} for p in BANKS], "scripts": self.scope_paths,
                "assets": self.asset_paths, "motion_scene": "res://" + RANGER}, state["profile"])
            state["script_text"] = result["scripts"]
            state["script_hashes"] = result["script_hashes"]
            state["script_storage"] = result["script_storage"]
            state["asset_hashes"] = result.get("asset_hashes", {})
            motion_key = state["pack_sha256"] + ":ranger-animations"
            self.motion_libraries[motion_key] = result.get("base_animations", {"status": "unresolved", "members": {}})
            state["base_motion_library"] = motion_key
            state["base_motion_evidence"] = {"pack_sha256": state["pack_sha256"], "path": RANGER}
            if len(state["script_text"]) < len(state["script_hashes"]):
                state["unresolved"].append("Compiled script hashes retained, but source text unavailable for per-action dependency mapping.")
            if not state["script_hashes"]:
                state["unresolved"].append("No script bytes readable from pack; do not assert full visual equivalence.")
            for path, bank in result["banks"].items():
                key = state["pack_sha256"] + ":" + path
                self.bank_dumps[key] = bank
                state["bank_sources"][path] = {"status": bank["status"], "pack_path": state["pack_path"],
                    "pack_sha256": state["pack_sha256"], "resource_path": "res://" + path, "dump_key": key}

    def bank(self, state, path):
        evidence = state["bank_sources"].get(path, {})
        return self.bank_dumps.get(evidence.get("sha256", evidence.get("dump_key")), {"status": evidence.get("status", "absent")})

    def global_groups(self):
        groups = defaultdict(list)
        for state in self.source_states.values():
            scripts = {p: h for p, h in state["script_hashes"].items() if is_visual(p)}
            bank_members = {path: {key: value["sha256"] for key, value in self.bank(state, path).get("members", {}).items()}
                            for path in BANKS}
            fingerprint = signature({"scripts": scripts, "bank_members": bank_members})
            state["presentation_fingerprint"] = fingerprint
            groups[fingerprint].append(state["profile"])
        return [{"key": "presentation-" + fingerprint[:16], "sha256": fingerprint, "profiles": profiles,
                 "equality_scope": "selected presentation source plus individual bank contents; not complete gameplay or scene equivalence",
                 "render_once_per_action_is_safe": False} for fingerprint, profiles in sorted(groups.items())]

    def prepare_art_analysis(self):
        for state in self.source_states.values():
            text = state["script_text"]
            routes = defaultdict(set)
            tokens = {p: set(STRING.findall(source)) for p, source in text.items()}
            for source in text.values():
                aliases = dict(re.findall(r'const\s+(\w+)\s*(?::=|=)\s*preload\("res://([^"\n]+)"\)', source))
                for action, alias in re.findall(r'"([a-z0-9_]+)"\s*:\s*(\w+)', source):
                    if alias in aliases and "/schools/" in aliases[alias]:
                        routes[action].add(aliases[alias])
            self.art_analysis[state["profile"]] = {"routes": routes, "tokens": tokens,
                "functions": {p: functions(source) for p, source in text.items()}}

    def shader_set(self, state, owners):
        # Follow shading dependencies without promoting traversed controller glue
        # into authored design keys.
        pending = list(owners)
        visited = set()
        shaders = {}
        while pending:
            path = pending.pop()
            if path in visited:
                continue
            visited.add(path)
            for reference in RESOURCE_REF.findall(state["script_text"].get(path, "")):
                dependency = reference.removeprefix("res://")
                if Path(dependency).suffix in {".gdshader", ".shader"}:
                    if dependency in state["script_hashes"]:
                        shaders[dependency] = state["script_hashes"][dependency]
                elif dependency.startswith("scripts/vfx/") and "/schools/" not in dependency:
                    pending.append(dependency)
        key = signature(shaders)
        self.script_sets.setdefault(key, shaders)
        return key

    def design_for(self, state, entry):
        action = str(entry["capture_id"])
        text = state["script_text"]
        analysis = self.art_analysis[state["profile"]]
        flags, owners, resources, composition = [], {}, {}, {}
        mesh_path = "scripts/vfx/mesh_ability_vfx.gd"
        ink_path = "scripts/vfx/action_ink.gd"
        spell_path = "scripts/vfx/spell_signatures.gd"
        palette_path = "scripts/vfx/vfx_palette.gd"
        fx_path = "scripts/vfx/mesh_vfx.gd"
        stock_path = "scripts/vfx/mesh_vfx_materials.gd"
        is_player_action = entry["side"] == "player" and entry["category"] in {"ability", "consumable"}
        is_player_action = is_player_action or entry["key"] == "player.attack.greatsword_overhead"
        active_mesh = mesh_path in text and "MeshAbility" in text.get(ink_path, "")
        ink_member = self.bank(state, BANKS[0]).get("members", {}).get(action)
        active_ink = ink_member and "action_ink.res" in text.get(ink_path, "")
        schools = sorted({p for p, tokens in analysis["tokens"].items()
                          if p.startswith("scripts/vfx/schools/") and action in tokens}
                         | analysis["routes"].get(action, set()))
        if is_player_action and active_mesh:
            mode = "authored_stock_composition"
            spells = constant_ids(text.get(spell_path, ""), "STAFF") | constant_ids(text.get(spell_path, ""), "WARDS")
            if action in spells:
                selected, matched = action_matches(text[spell_path], action)
                owners[spell_path + "#match-id=" + action] = sha(selected.encode())
                composition["source_slices"] = {spell_path: selected}
                if not matched:
                    flags.append("custom_spell_branch_unresolved")
            else:
                # Hash authored geometry/composition, not the whole beat dispatcher.
                mesh_source = text[mesh_path]
                membership = {name: action in constant_ids(mesh_source, name) for name in ("MOVERS", "EARTH", "POINTS")}
                composition["selection"] = membership
                specific = []
                for line in mesh_source.splitlines():
                    if line.lstrip().startswith(("#", "const ")):
                        continue
                    if re.search(r'\bid\s*==\s*"' + re.escape(action) + r'"', line):
                        specific.append(line.strip())
                composition["action_overrides"] = specific
                selected_functions = ["_movement"] if membership["MOVERS"] else []
                if membership["EARTH"]:
                    selected_functions.append("_earth")
                for name in selected_functions:
                    body = normalized(analysis["functions"][mesh_path].get(name, ""))
                    owners[mesh_path + "#" + name] = sha(body.encode())
                    composition.setdefault("source_slices", {})[mesh_path + "#" + name] = body
                primitives = {"charge", "impact"}
                primitives.update(["flight"] if membership["MOVERS"] else ["cast", "slash"])
                if membership["EARTH"]:
                    primitives.add("ground")
                for name, body in art_closure(text.get(fx_path, ""), primitives).items():
                    owners[fx_path + "#" + name] = sha(body.encode())
                    composition.setdefault("source_slices", {})[fx_path + "#" + name] = body
                flags.append("routing_and_procedural_emitter_differences_retained_separately")
            if action in spells:
                for name, body in art_closure(text.get(fx_path, ""), {"Assembly", "Timing"}).items():
                    owners[fx_path + "#" + name] = sha(body.encode())
                    composition.setdefault("source_slices", {})[fx_path + "#" + name] = body
            material = normalized(analysis["functions"].get(stock_path, {}).get("material", ""))
            owners[stock_path + "#material"] = sha(material.encode())
            composition["palette_entries"] = palette_entries(text.get(palette_path, ""), action)
            selected_literals = set()
            for body in composition.get("source_slices", {}).values():
                selected_literals.update(STRING.findall(body))
            for value in composition["palette_entries"]:
                selected_literals.update(STRING.findall(value))
            for name in selected_literals:
                path = "assets/vfx/enemy_meshes/" + name + ".glb"
                if path in state["asset_hashes"]:
                    resources[path] = state["asset_hashes"][path]
            noise = "assets/vfx/seamless_noise.png"
            if noise in state["asset_hashes"]:
                resources[noise] = state["asset_hashes"][noise]
            shader_owners = [stock_path]
        elif is_player_action and active_ink:
            mode = "authored_action_ink"
            resources[BANKS[0] + "#" + action] = ink_member["sha256"]
            shader_owners = [ink_path]
        elif is_player_action and schools:
            mode = "authored_school"
            literal_keys = set()
            for path in schools:
                if path not in text:
                    flags.append("school_source_unavailable")
                    continue
                selected, _ = action_matches(text[path], action)
                owners[path] = sha(selected.encode())
                literal_keys.update(STRING.findall(selected))
            for name, member in self.bank(state, BANKS[1]).get("members", {}).items():
                if name in literal_keys:
                    resources[BANKS[1] + "#" + name] = member["sha256"]
            shader_owners = schools
            flags.append("shared_school_owner_may_contain_other_action_branches")
        else:
            candidates = [p for p in entry.get("source_paths", []) if p in text
                and (Path(p).suffix in {".gdshader", ".shader"}
                     or re.search(r"(?:_fx|_visual|_ink)$", Path(p).stem))]
            if candidates:
                mode = "dedicated_art_owner"
                for path in candidates:
                    selected, _ = action_matches(text[path], action)
                    owners[path] = sha(selected.encode())
                shader_owners = candidates
                flags.append("art_owner_action_branch_mapping_may_be_shared")
            else:
                return None, ["art_owner_unresolved_not_a_distinct_design_claim"]
        shaders = self.shader_set(state, shader_owners)
        composition.pop("source_slices", None)
        owners_key = signature(owners)
        self.script_sets.setdefault(owners_key, owners)
        design = {"mode": mode, "art_owner_set": owners_key, "shader_set": shaders,
                  "resource_members": resources, "composition": composition}
        key = "design-" + signature(design)[:20]
        self.designs.setdefault(key, design)
        return key, flags

    def profile_set(self, profiles):
        values = sorted(set(profiles))
        key = "profiles-" + signature(values)[:20]
        self.profile_sets.setdefault(key, values)
        return key

    def action_groups(self):
        self.prepare_art_analysis()
        result = []
        for entry in self.catalog:
            if not entry.get("capture_id"):
                continue
            action = str(entry["capture_id"])
            designs, motions, uncertainties, definitions = (defaultdict(list) for _ in range(4))
            evidence = defaultdict(list)
            for row in entry.get("source_evidence", []):
                evidence[row.get("profile")].append(row)
            definitions_by_rules_hash = {}
            for profile, rows in evidence.items():
                state = self.source_states.get(profile)
                if state and state["script_hashes"].get("scripts/ability_rules.gd"):
                    definitions_by_rules_hash[state["script_hashes"]["scripts/ability_rules.gd"]] = rows
            for state in self.source_states.values():
                profile = state["profile"]
                design, flags = self.design_for(state, entry)
                designs[design or "unresolved"].append(profile)
                rows = evidence.get(profile) or definitions_by_rules_hash.get(state["script_hashes"].get("scripts/ability_rules.gd"), [])
                for row in rows:
                    if row.get("definition_sha256"):
                        definitions[row["definition_sha256"]].append(profile)
                motion = None
                performance = self.bank(state, BANKS[2]).get("members", {}).get(action)
                performance_active = any("action_performances.res" in source for source in state["script_text"].values())
                if performance and performance_active:
                    motion = {"kind": "authored_performance", "member": action, "sha256": performance["sha256"],
                              "algorithm": "godot-animation-storage-v1"}
                else:
                    animation_names = sorted({row["animation"] for row in rows if row.get("animation")})
                    library = self.motion_libraries.get(state.get("base_motion_library"), {})
                    clips = {name: library.get("members", {}).get(name) for name in animation_names}
                    clips = {name: value for name, value in clips.items() if value}
                    if clips:
                        motion = {"kind": "authored_base_clips", "clips": clips}
                    else:
                        flags.append("authored_clip_mapping_unresolved")
                if motion:
                    motion_key = "motion-" + signature(motion)[:20]
                    self.motions.setdefault(motion_key, motion)
                    motions[motion_key].append(profile)
                else:
                    motions["unresolved"].append(profile)
                flags.append("procedural_pose_adjustments_not_equated_to_authored_clip_versions")
                if state.get("unresolved"):
                    flags.append("source_profile_has_additional_uncertainties")
                for flag in sorted(set(flags)):
                    uncertainties[flag].append(profile)
            result.append({"catalog_key": entry["key"], "capture_id": action,
                "design_groups": [{"design": key, "profile_set": self.profile_set(profiles)} for key, profiles in sorted(designs.items())],
                "motion_groups": [{"motion": key, "profile_set": self.profile_set(profiles)} for key, profiles in sorted(motions.items())],
                "definition_evidence": [{"sha256": key, "profile_set": self.profile_set(profiles)} for key, profiles in sorted(definitions.items())],
                "uncertainties": {flag: self.profile_set(profiles) for flag, profiles in uncertainties.items()},
                "capture_selection": "one exemplar per resolved ART group; motion separately; unresolved sources remain review obligations"})
        return result

    def member_groups(self):
        grouped = {path: defaultdict(lambda: defaultdict(list)) for path in BANKS}
        bank_variants = {path: {} for path in BANKS}
        for state in self.source_states.values():
            for path in BANKS:
                bank = self.bank(state, path)
                if bank.get("status") != "loaded":
                    continue
                values = {key: value["sha256"] for key, value in bank.get("members", {}).items()}
                bank_variants[path].setdefault(signature(values), {"members": values, "profiles": []})["profiles"].append(state["profile"])
                for name, checksum in values.items():
                    grouped[path][name][checksum].append(state["profile"])
        members = {path: [{"member": name, "versions": [{"sha256": checksum, "profiles": profiles}
                     for checksum, profiles in sorted(versions.items())]}
                     for name, versions in sorted(names.items())] for path, names in grouped.items()}
        comparisons = []
        for path, variants in bank_variants.items():
            ordered = sorted(variants.items())
            for index, (left_key, left) in enumerate(ordered):
                for right_key, right in ordered[index + 1:]:
                    common = left["members"].keys() & right["members"].keys()
                    comparisons.append({"bank": path, "left_member_set_sha256": left_key, "right_member_set_sha256": right_key,
                        "left_profiles": left["profiles"], "right_profiles": right["profiles"],
                        "changed_members": sorted(k for k in common if left["members"][k] != right["members"][k]),
                        "unchanged_members": sorted(k for k in common if left["members"][k] == right["members"][k]),
                        "left_only_members": sorted(left["members"].keys() - right["members"].keys()),
                        "right_only_members": sorted(right["members"].keys() - left["members"].keys())})
        return members, comparisons

    def result(self):
        runtime_groups = self.global_groups()
        actions = self.action_groups()
        resource_groups, comparisons = self.member_groups()
        profiles = [{k: v for k, v in state.items() if k != "script_text"} for state in self.source_states.values()]
        charge = next((a for a in actions if a["catalog_key"] == "player.ability.charge"), {})
        return {"schema": 2, "generated_at": datetime.now(timezone.utc).isoformat(),
            "summary": {"source_profiles": len(profiles), "catalog_actions": len(actions),
                "authored_design_records": len(self.designs), "authored_motion_records": len(self.motions),
                "base_animation_libraries": len(self.motion_libraries), "godot_metadata_runs": len(self.godot_runs),
                "charge_resolved_art_groups": sum(g["design"] != "unresolved" for g in charge.get("design_groups", [])),
                "charge_unresolved_sources": sum(len(self.profile_sets[g["profile_set"]]) for g in charge.get("design_groups", []) if g["design"] == "unresolved"),
                "errors": len(self.errors)},
            "reader_sha256": sha(READER.read_bytes()),
            "recording_index_reference": ".runtime/attack-history-review/work/recording_index.json",
            "contract": {"purpose": "Practical authored ART capture matrix with independent motion and unresolved-source obligations.",
                "recording_index_modified": False,
                "art_key_excludes": ["actor", "input", "physics", "controller", "whole ability definitions", "camera", "timestamps", "whole-bank changes", "animation changes"],
                "motion_policy": "Per-animation resource or GLB accessor/target fingerprints. Whole actor and procedural-pose edits are evidence, not additional authored clips.",
                "uncertainty_policy": "Unresolved is a source-review bucket, never a distinct design and never proof of equality. Do not omit its footage.",
                "shared_owner_policy": "Shared art-school/helper ownership can conservatively split art groups; source-profile runtime groups are NOT capture versions.",
                "frozen_profiles": [p["profile"] for p in profiles if p["profile"] in {"current-frozen", "shared-foundation"}],
                "compact_references": "Actions reference immutable designs, motions, script_sets and profile_sets; source profiles retain delivery hashes once."},
            "source_profiles": profiles, "runtime_evidence_groups_not_designs": runtime_groups,
            "designs": self.designs, "motions": self.motions, "script_sets": self.script_sets, "profile_sets": self.profile_sets,
            "resource_banks": self.bank_dumps, "base_animation_libraries": self.motion_libraries,
            "actions": actions, "resource_member_groups": resource_groups, "bank_member_comparisons": comparisons,
            "errors": self.errors, "metadata_reader_runs": self.godot_runs}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--godot", type=Path, default=None)
    parser.add_argument("--project", action="append", default=[], metavar="KEY=PATH",
                        help="include an explicit parent-frozen private project without changing source_profiles.json")
    args = parser.parse_args()
    root = args.repo.resolve()
    engine = args.godot or Path(os.environ.get("GODOT_PATH", str(root / ".runtime/godot/Godot_v4.7.2-stable_win64_console.exe")))
    engine = engine.resolve()
    if not engine.is_file():
        parser.error("Supply the retained Godot engine with --godot or GODOT_PATH")
    work = root / ".runtime/attack-history-review/work"
    grouper = Grouper(root, engine, work)
    defaults = [("current-frozen", "current"), ("shared-foundation", "shared-foundation")]
    explicit_keys = {spec.partition("=")[0] for spec in args.project}
    for key, directory in defaults:
        relative = ".runtime/attack-history-review/projects/" + directory
        if key not in explicit_keys and (root / relative / "project.godot").is_file():
            args.project.append(key + "=" + relative)
    for spec in args.project:
        key, separator, value = spec.partition("=")
        project = (root / value).resolve()
        if not separator or not key or not project.is_relative_to(root) or not (project / "project.godot").is_file():
            parser.error("--project requires KEY=PATH to a project inside this repository")
        if any(p["key"] == key for p in grouper.profiles):
            parser.error("Duplicate project profile key: " + key)
        grouper.profiles.append({"key": key, "kind": "saved_project", "project_path": project.relative_to(root).as_posix(),
            "source_asset_links": [{"path": child.relative_to(root).as_posix(), "target": str(child.resolve())}
                                   for child in project.iterdir() if child.is_symlink() or bool(getattr(child.lstat(), "st_file_attributes", 0) & 0x400)]})
    grouper.collect()
    grouper.collect_motion()
    with tempfile.TemporaryDirectory(prefix="fingerprint-reader-", dir=work) as temporary:
        scratch = Path(temporary)
        (scratch / "project.godot").write_text('config_version=5\n[application]\nconfig/name="Historical resource metadata reader"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n', encoding="utf-8")
        grouper.inspect_banks(scratch)
    result = grouper.result()
    (work / "visual_version_groups.json").write_text(json.dumps(result, separators=(",", ":"), ensure_ascii=False) + "\n", encoding="utf-8")
    print("Per-bank member comparisons:")
    for comparison in result["bank_member_comparisons"]:
        print(comparison["bank"], "changed=", len(comparison["changed_members"]),
              "unchanged=", len(comparison["unchanged_members"]),
              "left_only=", len(comparison["left_only_members"]), "right_only=", len(comparison["right_only_members"]))
    print(json.dumps(result["summary"], indent=2))
    for error in grouper.errors:
        print(json.dumps(error))


if __name__ == "__main__":
    main()
