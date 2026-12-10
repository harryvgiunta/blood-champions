"""Select and capture source-grounded missing historical spell design/motion groups.

The source matrix defines equality; mutable historical working-tree recordings are
not silently equated to today's art. Existing source-stamped movies remain reusable.
Only this tool's coverage output and new capture folders are written.
"""
from __future__ import annotations

import argparse
import collections
import json
import os
from pathlib import Path
import subprocess
import sys

from player_catalog import ROOT, WORK, load, save, relative, encoded_offset

REPORT = WORK / "legacy_spell_coverage.json"
FINAL = ROOT / ".runtime/attack-history-review/captures/final"
STAGED = {
    "git-3d887df4033e": ".runtime/attack-history-review/projects/pre-foundation",
    **{key: ".runtime/attack-history-review/projects/" + key for key in (
        "git-010da93d3481", "git-1f4462e670c8", "git-28ba8f165f02", "git-e11b006ef1ff")},
    "git-010da93d3481": ".runtime/attack-history-review/projects/git-010da93d3481-complete",
}


def norm(path):
    return str((ROOT / str(path).replace("\\", "/")).resolve()).lower() if path else None


def matrix():
    groups = load(WORK / "visual_version_groups.json")
    profiles = {p["key"]: p for p in load(WORK / "source_profiles.json")["profiles"]}
    canonical = {}
    for evidence in groups["source_profiles"]:
        key = evidence["profile"]
        canonical[key] = dict(profiles.get(key, {}), **evidence, key=key)
        if key in STAGED:
            path = ROOT / STAGED[key]
            stamp = path / "history-source.json"
            if stamp.is_file():
                identity = load(stamp)
                if identity.get("origin", {}).get("commit", "").startswith(key.removeprefix("git-")):
                    canonical[key]["project_path"] = STAGED[key]
        if any(link.get("mutable_target") for link in canonical[key].get("source_asset_links", [])):
            canonical[key]["unavailable_reason"] = "Historical asset root links to mutable current assets; native reconstruction refused"
            canonical[key]["project_path"] = None
    staged = WORK / "legacy_spell_native_staging.json"
    if staged.is_file():
        for item in load(staged)["results"]:
            if item.get("status") == "ready":
                canonical[item["profile"]]["project_path"] = item["project_path"]
    actions = [a for a in groups["actions"] if a["catalog_key"].startswith(("player.ability.", "player.consumable."))]
    return groups, canonical, actions


def existing_recordings(profiles, actions):
    action_ids = {a["capture_id"]: a["catalog_key"] for a in actions}
    project_keys = {norm(p.get("project_path")): key for key, p in profiles.items() if p.get("project_path")}
    pack_keys = {norm(p.get("pack_path")): key for key, p in profiles.items() if p.get("pack_path")}
    calibration = load(WORK / "frame_calibration.json")
    records = []
    for candidate in load(WORK / "player_candidates.json")["candidates"]:
        if candidate["catalog_key"] not in action_ids.values():
            continue
        profile = pack_keys.get(norm(candidate.get("source_pack"))) or project_keys.get(norm(candidate.get("source_project")))
        # The path '.' in an earlier source stamp is mutable: never label its old
        # before/after footage as the present working-tree design.
        if not profile or profile == "working-tree":
            continue
        clip = ROOT / candidate["media_path"]
        if not clip.is_file():
            continue
        measured = calibration.get(candidate["media_path"])
        if candidate.get("requires_frame_calibration") and measured is None:
            continue
        offset = int(measured.get("offset", 0)) if candidate.get("requires_frame_calibration") else 0
        records.append(dict(catalog_key=candidate["catalog_key"], profile=profile,
            media_path=candidate["media_path"], manifest_path=candidate["manifest_path"],
            source_manifest=candidate["provenance"], view=candidate.get("view"), fps=candidate["fps"],
            start_frame=candidate["start_frame"] + offset, end_frame_exclusive=candidate["end_frame_exclusive"] + offset,
            status="recorded", calibration=measured, capture_mode=candidate.get("capture_mode"),
            source_match="retained_source_stamp_path", reused=True))
    roots = [FINAL, ROOT / ".runtime/attack-history-review/captures/legacy-validation-reference",
             ROOT / ".runtime/attack-history-review/captures/legacy-validation-pack"]
    seen = set()
    for base in roots:
        if not base.exists():
            continue
        for path in base.rglob("manifest.json"):
            if "cases" in path.parts:
                continue
            source_path = path.parent / "source.json"
            if not source_path.is_file():
                continue
            source, manifest = load(source_path), load(path)
            profile = source.get("profile")
            if profile not in profiles:
                profile = pack_keys.get(norm(source.get("pack"))) or project_keys.get(norm(source.get("project")))
            if profile not in profiles:
                continue
            media = manifest.get("media_path", "rehearsal.avi")
            movie = ROOT / media
            if not movie.is_file():
                movie = path.parent / media
            if not movie.is_file():
                continue
            pending = bool(manifest.get("requires_frame_calibration", False))
            if "draw_offset" not in manifest and source.get("driver") != "tools/attack_history/legacy_spell_capture.gd":
                pending = True
            offset = 0
            if "draw_offset" not in manifest and source.get("driver") == "tools/attack_history/legacy_spell_capture.gd":
                log = path.parent / "godot.log"
                if not log.is_file() or "Done recording movie at path:" not in log.read_text(encoding="utf-8", errors="replace"):
                    continue
                first = next((t for t in manifest.get("takes", []) if "start_draw" in t and "end_draw" in t and not t.get("errors")), None)
                if first:
                    offset, _ = encoded_offset(movie, first["start_draw"])
            for take in manifest.get("takes", []):
                id = take.get("id")
                if id not in action_ids or "end_draw" not in take or take.get("errors"):
                    continue
                identity = (str(movie), id, take["end_draw"])
                if identity in seen:
                    continue
                seen.add(identity)
                start = take.get("start_frame", take.get("start_draw", take.get("press_draw")))
                if start is None:
                    continue
                records.append(dict(catalog_key=action_ids[id], profile=profile, media_path=relative(movie),
                    manifest_path=relative(path), source_manifest=relative(source_path), view=take.get("view", manifest.get("view")),
                    fps=manifest.get("fps", 60), start_frame=start + offset,
                    end_frame_exclusive=take.get("end_frame_exclusive", take["end_draw"] + 1) + offset,
                    status="recorded_pending_parent_calibration" if pending else "recorded",
                    capture_mode=take.get("capture_mode", source.get("capture_mode", "performed_gameplay")),
                    source_match="explicit_profile_or_native_snapshot_path", reused=True,
                    events=take.get("events", [])))
    return records


def native_catalogs(profiles):
    projects = {norm(p.get("project_path")): key for key, p in profiles.items() if p.get("project_path")}
    packs = {norm(p.get("pack_path")): key for key, p in profiles.items() if p.get("pack_path")}
    catalogs = {}
    for base in (FINAL, ROOT / ".runtime/attack-history-review/captures/legacy-validation-reference",
                 ROOT / ".runtime/attack-history-review/captures/legacy-validation-pack"):
        if not base.exists():
            continue
        for path in base.rglob("inspection.json"):
            stamp = path.parent / "source.json"
            if not stamp.is_file():
                continue
            source = load(stamp)
            key = source.get("profile")
            if key not in profiles:
                key = packs.get(norm(source.get("pack"))) or projects.get(norm(source.get("project")))
            if key in profiles and key not in catalogs:
                catalogs[key] = dict(ids=load(path)["catalog"], evidence=relative(path))
    return catalogs


def build_plan():
    groups, profiles, actions = matrix()
    recordings = existing_recordings(profiles, actions)
    index = collections.defaultdict(list)
    for number, record in enumerate(recordings):
        index[(record["catalog_key"], record["profile"])].append(number)
    equivalence_path = WORK / "legacy_spell_source_equivalence.json"
    equivalent = {key: [key] for key in profiles}
    if equivalence_path.is_file():
        for group in load(equivalence_path)["groups"]:
            for key in group["profiles"]:
                equivalent[key] = group["profiles"]
    catalogs = native_catalogs(profiles)
    original_index = {key: tuple(values) for key, values in index.items()}
    for key in profiles:
        for peer in equivalent[key]:
            if peer in catalogs and key not in catalogs:
                catalogs[key] = dict(catalogs[peer], equivalent_source=peer)
            if key == peer:
                continue
            for action in actions:
                index[(action["catalog_key"], key)].extend(original_index.get((action["catalog_key"], peer), []))
    requirements, unresolved = [], []
    art_alias_path = WORK / "legacy_spell_art_aliases.json"
    art_aliases = {(row["catalog_key"], row["from_design"]): row for row in load(art_alias_path)["aliases"]} if art_alias_path.is_file() else {}
    for action in actions:
        for field, kind in (("design_groups", "design"), ("motion_groups", "motion")):
            for group in action[field]:
                original_profiles = groups["profile_sets"][group["profile_set"]]
                alias = art_aliases.get((action["catalog_key"], group[kind])) if kind == "design" else None
                eligible = alias["native_profiles"] if alias else original_profiles
                requirement = dict(catalog_key=action["catalog_key"], capture_id=action["capture_id"],
                    kind=kind, group=group[kind], profiles=eligible, original_profile_set=original_profiles,
                    art_alias_evidence=relative(art_alias_path) if alias else None)
                matches = [n for p in eligible for n in index[(action["catalog_key"], p)]
                           if kind != "design" or recordings[n].get("view") != "motion"]
                requirement.update(recordings=matches, status="recorded" if matches else "missing")
                if not matches and all(profiles[p].get("unavailable_reason") for p in eligible):
                    requirement["status"] = "source_reconstruction_gap"
                    requirement["reasons"] = [{"profile": p, "reason": profiles[p]["unavailable_reason"],
                                               "evidence": profiles[p].get("source_asset_links", [])} for p in eligible]
                if group[kind] == "unresolved":
                    for profile in eligible:
                        match = list(dict.fromkeys(n for n in index[(action["catalog_key"], profile)]
                                                   if kind != "design" or recordings[n].get("view") != "motion"))
                        absent = profile in catalogs and action["capture_id"] not in catalogs[profile]["ids"]
                        unresolved.append(dict(requirement, profiles=[profile], recordings=match,
                            status="absent_native_catalog" if absent else ("recorded" if match else "missing"),
                            absent_evidence=catalogs[profile] if absent else None,
                            equality_evidence=relative(equivalence_path) if len(equivalent[profile]) > 1 else None))
                else:
                    requirements.append(requirement)
    additional_path = WORK / "legacy_spell_additional_obligations.json"
    if additional_path.is_file():
        for obligation in load(additional_path)["obligations"]:
            for id in obligation["ids"]:
                key = "player.ability." + id
                matches = list(dict.fromkeys(index[(key, obligation["profile"])]))
                requirements.append(dict(catalog_key=key, capture_id=id, kind="source_visual_difference",
                    group=obligation["key"], profiles=[obligation["profile"]], recordings=matches,
                    status="recorded" if matches else "missing", evidence=relative(additional_path)))
    remaining = [r for r in requirements if r["status"] == "missing"]
    selection = collections.defaultdict(set)
    while remaining:
        choices = collections.Counter(p for r in remaining for p in r["profiles"])
        def score(key):
            item = profiles[key]
            native = bool(item.get("project_path") or item.get("pack_path"))
            return (native, choices[key], item.get("kind") == "saved_project", key)
        chosen = max(choices, key=score)
        matched = [r for r in remaining if chosen in r["profiles"]]
        selection[chosen].update(r["capture_id"] for r in matched)
        remaining = [r for r in remaining if chosen not in r["profiles"]]
    for requirement in unresolved:
        if requirement["status"] != "missing":
            continue
        profile = requirement["profiles"][0]
        peers = [key for key in equivalent[profile] if key in profiles]
        representative = max(peers, key=lambda key: (bool(profiles[key].get("project_path") or profiles[key].get("pack_path")),
                                                    profiles[key].get("kind") == "saved_project", key))
        selection[representative].add(requirement["capture_id"])
    for key, ids in selection.items():
        if key in catalogs:
            ids.intersection_update(catalogs[key]["ids"])
    jobs = [dict(profile=key, project_path=profiles[key].get("project_path"), pack_path=profiles[key].get("pack_path"),
                 commit=profiles[key].get("commit"), ids=sorted(ids), status="pending") for key, ids in selection.items()]
    prior = load(REPORT) if REPORT.is_file() else {}
    report = dict(schema=1, input_matrix=relative(WORK / "visual_version_groups.json"),
                  requirements=requirements, unresolved=unresolved, selection=jobs, recordings=recordings,
                  runs=prior.get("runs", []), unsupported=[r for r in unresolved if r["status"] == "absent_native_catalog"],
                  reconstruction_gaps=[r for r in requirements if r["status"] == "source_reconstruction_gap"],
                  visual_inspection=[relative(WORK / name) for name in ("legacy_spell_inspections.json", "legacy_spell_family_inspections.json", "legacy_spell_foundation_inspections.json")],
                  native_equality_evidence=relative(equivalence_path),
                  art_alias_evidence=relative(art_alias_path),
                  counts=dict(actions=len(actions), resolved_requirements=len(requirements),
                              recorded_requirements=sum(r["status"] == "recorded" for r in requirements),
                              missing_requirements=sum(r["status"] == "missing" for r in requirements),
                              unresolved_source_obligations=len(unresolved),
                              unresolved_missing=sum(r["status"] == "missing" for r in unresolved),
                              unresolved_absent=sum(r["status"] == "absent_native_catalog" for r in unresolved),
                              selected_cases=sum(len(j["ids"]) for j in jobs), recordings=len(recordings)),
                  policy="Only resolved profile-set membership proves an art/motion group match. Missing source catalog IDs are preserved with native inspection evidence. Old mutable working-tree stamps are not equated to current art. Unresolved buckets are not declared covered by an arbitrary exemplar.")
    save(REPORT, report)
    return report


def run(args):
    report = build_plan()
    requested = set(args.profiles.split(",")) if args.profiles else None
    jobs = [j for j in report["selection"] if requested is None or j["profile"] in requested]
    for job in jobs:
        if not job.get("project_path") and not job.get("pack_path"):
            print("LEGACY_ARCHIVE_NEEDS_STAGE " + job["profile"], flush=True)
            continue
        project = ROOT / job["project_path"] if job.get("project_path") else None
        if project and not (project / ".godot/global_script_class_cache.cfg").is_file():
            print("LEGACY_ARCHIVE_NEEDS_IMPORT " + job["profile"], flush=True)
            continue
        for start in range(0, len(job["ids"]), args.batch_size):
            ids = job["ids"][start:start + args.batch_size]
            output = FINAL / ("legacy-spells-" + job["profile"])
            source = ["--project", str(project)] if project else ["--pack", str(ROOT / job["pack_path"])]
            command = [sys.executable, str(ROOT / "tools/attack_history/legacy_spell_capture.py"), "capture", *source,
                       "--profile", job["profile"], "--ids", ",".join(ids), "--out", str(output), "--timeout", str(args.timeout)]
            if args.archived_driver:
                command.extend(["--archived-driver", str(args.archived_driver.resolve(strict=True))])
            print("LEGACY_ARCHIVE_BATCH " + job["profile"] + " " + ",".join(ids), flush=True)
            result = subprocess.run(command, cwd=ROOT)
            current = load(REPORT)
            current["runs"].append(dict(profile=job["profile"], ids=ids, returncode=result.returncode, command=command))
            save(REPORT, current)
            report = build_plan()
            if result.returncode:
                print("LEGACY_ARCHIVE_BATCH_FAILED " + job["profile"] + " " + ",".join(ids), flush=True)
                if not args.continue_after_failure:
                    return result.returncode
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("plan", "run"))
    parser.add_argument("--profiles", default="")
    parser.add_argument("--archived-driver", type=Path, help="use the preserved native driver for selected historical builds")
    parser.add_argument("--batch-size", type=int, default=4)
    parser.add_argument("--timeout", type=float, default=240)
    parser.add_argument("--continue-after-failure", action="store_true")
    args = parser.parse_args()
    if not 1 <= args.batch_size <= 8:
        parser.error("Use 1..8 native cases per renderer lifetime")
    if args.command == "plan":
        print(json.dumps(build_plan()["counts"]))
    else:
        raise SystemExit(run(args))


if __name__ == "__main__":
    main()
