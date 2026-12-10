"""Conservative native-source equality and staging for unresolved spell obligations.

Byte-identical packs share one source. Source projects/Git share only when the
complete transitive res:// resource closure rooted in the player's cast/runtime
scripts, plus all VFX and character resources, has identical Git blob identities.
Camera/scene framing is deliberately not a spell-art or authored-motion version.
"""
from __future__ import annotations
import argparse
import collections
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from player_catalog import ROOT, WORK, load, save, relative

OUT = WORK / "legacy_spell_source_equivalence.json"
ROOTS = ["scripts/ability_rules.gd", "scripts/ability_runner.gd", "scripts/ability_fx.gd",
         "scripts/ability_signatures.gd", "scripts/archer.gd", "scripts/combat.gd", "scripts/arrow.gd",
         "scripts/spell_projectile.gd", "scripts/fire_ray.gd", "scripts/backstab_ability.gd",
         "scripts/warband/warband_body.gd", "scripts/warband/warband_abilities.gd", "scripts/player_state.gd"]
TEXT = {".gd", ".gdshader", ".gdshaderinc", ".tres", ".tscn", ".json", ".import"}


def git(command):
    return subprocess.check_output(["git", *command], cwd=ROOT)


def git_tree(commit):
    entries = {}
    for line in git(["ls-tree", "-r", "-z", commit]).split(b"\0"):
        if not line:
            continue
        meta, name = line.split(b"\t", 1)
        mode, kind, oid = meta.split()
        if kind == b"blob":
            entries[name.decode()] = oid.decode()
    return entries


def blob_oid(path):
    digest = hashlib.sha1()
    size = path.stat().st_size
    digest.update(f"blob {size}\0".encode())
    with path.open("rb") as stream:
        for data in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(data)
    return digest.hexdigest()


def closure(profile, text_cache):
    project = ROOT / profile["project_path"] if profile.get("project_path") else None
    commit = profile.get("commit")
    if commit and profile["kind"] == "git":
        tree = git_tree(commit)
        def read_source(name):
            oid = tree[name]
            if oid not in text_cache:
                text_cache[oid] = git(["cat-file", "blob", oid]).decode("utf-8", errors="replace")
            return text_cache[oid]
    else:
        tree = {}
        for folder in ("scripts", "shaders", "assets", "scenes"):
            base = project / folder
            if not base.exists():
                continue
            for parent, dirs, files in os.walk(base):
                dirs[:] = [d for d in dirs if d != ".godot"]
                for name in files:
                    path = Path(parent) / name
                    tree[path.relative_to(project).as_posix()] = None
        def read_source(name):
            return (project / name).read_text(encoding="utf-8", errors="replace")
    chosen = set()
    pending = list(ROOTS)
    # Include full banks/textures and character animation/model resources even
    # when native code constructs their resource names at runtime.
    pending += [name for name in tree if name.startswith(("assets/vfx/", "assets/characters/", "scripts/vfx/"))
                and not name.endswith((".uid", ".import"))]
    absent = set()
    while pending:
        name = pending.pop()
        if name in chosen or name in absent:
            continue
        if name not in tree:
            # Generated resource prefixes must match all actual authored members.
            matches = [path for path in tree if path.startswith(name)]
            if matches:
                pending.extend(matches)
            else:
                absent.add(name)
            continue
        chosen.add(name)
        if Path(name).suffix not in TEXT:
            continue
        text = read_source(name)
        for resource in re.findall(r'res://([^"\s)]+)', text):
            resource = resource.rstrip("'\\")
            if "%" in resource:
                resource = resource.split("%", 1)[0]
            if resource.endswith("/"):
                pending.extend(path for path in tree if path.startswith(resource))
            else:
                pending.append(resource)
    fingerprints = {name: tree[name] or blob_oid(project / name) for name in sorted(chosen)}
    for name in sorted(absent):
        fingerprints[name] = "absent"
    return fingerprints


def build():
    profiles = [p for p in load(WORK / "source_profiles.json")["profiles"] if p["kind"] in ("git", "saved_project", "pack")]
    cache, groups, sources = {}, collections.defaultdict(list), []
    for profile in profiles:
        key = profile["key"]
        if profile["kind"] == "pack":
            signature = "pck-" + profile["pck_sha256"]
            proof = {"pck_sha256": profile["pck_sha256"]}
        elif any(link.get("mutable_target") for link in profile.get("source_asset_links", [])):
            signature = "unreconstructable-" + key
            proof = {"mutable_asset_links": profile["source_asset_links"], "equality_rejected": True}
        else:
            proof = closure(profile, cache)
            signature = "native-" + hashlib.sha256(json.dumps(proof, sort_keys=True).encode()).hexdigest()
        groups[signature].append(key)
        sources.append(dict(profile=key, fingerprint=signature, proof=proof,
                            project_path=profile.get("project_path"), pack_path=profile.get("pack_path"), commit=profile.get("commit")))
        print("SPELL_NATIVE_IDENTITY", key, len(proof), signature, flush=True)
    report = dict(schema=1, roots=ROOTS, sources=sources,
                  groups=[dict(key=key, profiles=members) for key, members in groups.items()],
                  scope="Exact transitive native player source/resource closure plus full VFX and character banks; native timing/controllers included. Distinct camera or world dressing alone is not new authored spell art.")
    save(OUT, report)
    return report


def stage():
    report = load(OUT)
    profiles = {p["key"]: p for p in load(WORK / "source_profiles.json")["profiles"]}
    matrix = load(WORK / "visual_version_groups.json")
    needed = {profile for action in matrix["actions"] if action["catalog_key"].startswith(("player.ability.", "player.consumable."))
              for group in action["design_groups"] if group["design"] == "unresolved"
              for profile in matrix["profile_sets"][group["profile_set"]]}
    sys.path.insert(0, str(ROOT / "tools"))
    from run_tests import engine_path
    results = []
    projects = ROOT / ".runtime/attack-history-review/projects"
    staged_commits = {}
    for stamp in projects.glob("*/history-source.json"):
        if stamp.parent.name.startswith(".capture-window-"):
            continue
        identity = load(stamp)
        if identity.get("origin", {}).get("kind") == "git" and not identity.get("recovered_evidence"):
            commit = identity["origin"].get("commit")
            if commit:
                previous = staged_commits.get(commit)
                if previous is None or (stamp.parent / ".godot/global_script_class_cache.cfg").is_file():
                    staged_commits[commit] = stamp.parent
    for group in report["groups"]:
        candidates = [profiles[key] for key in group["profiles"] if key in needed]
        if not candidates or any(p.get("project_path") or p.get("pack_path") for p in candidates):
            continue
        picked = candidates[0]
        key, commit = picked["key"], picked["commit"]
        destination = staged_commits.get(commit, projects / (key + "-native-unresolved"))
        if not (destination / "history-source.json").is_file():
            subprocess.run([sys.executable, str(ROOT / "tools/attack_history/stage_sources.py"), "--git", commit,
                "--out", str(destination), "--key", key, "--label", "Native unresolved historical spell source " + key], check=True, cwd=ROOT)
        if not (destination / ".godot/global_script_class_cache.cfg").is_file():
            with tempfile.TemporaryDirectory(prefix="legacy-unresolved-import-") as sandbox:
                env = os.environ.copy()
                env.update({name: sandbox for name in ("APPDATA", "LOCALAPPDATA", "HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME")})
                with (destination / "native-import.log").open("wb") as log:
                    result = subprocess.run([engine_path(), "--headless", "--path", str(destination), "--editor", "--import", "--quit"],
                        env=env, stdout=log, stderr=subprocess.STDOUT, timeout=240)
                print("UNRESOLVED_NATIVE_IMPORT", key, result.returncode, flush=True)
                if result.returncode:
                    results.append(dict(profile=key, status="import_failed", log=relative(destination / "native-import.log")))
                    continue
        results.append(dict(profile=key, project_path=relative(destination), status="ready", equivalent_profiles=group["profiles"]))
        save(WORK / "legacy_spell_native_staging.json", dict(schema=1, results=results))
    save(WORK / "legacy_spell_native_staging.json", dict(schema=1, results=results))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("identity", "stage"))
    args = parser.parse_args()
    build() if args.command == "identity" else stage()


if __name__ == "__main__":
    main()
