"""Merge historical catalogs/recordings into a stable numbered editing plan.

IDs are persisted independently of ordering so adding an older recovered take
never changes an ID the user may already have selected. Camera alternatives
and byte-identical source intervals remain provenance, not extra designs.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
from fractions import Fraction
import hashlib
import io
import json
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".runtime/attack-history-review/work"


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def save(path: Path, data: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def rel(path: Path) -> str:
    return path.resolve().relative_to(ROOT).as_posix()


def file_date(path: Path) -> str:
    return datetime.fromtimestamp(path.stat().st_mtime, timezone.utc).isoformat()


def avi_frames(path: Path, wanted: set[int]) -> dict[int, bytes]:
    result = {}
    with path.open("rb") as movie:
        header = movie.read(65536)
        if header[:4] != b"RIFF" or header[8:12] != b"AVI ":
            raise ValueError("Expected a Godot MJPEG AVI for draw calibration")
        movie.seek(header.index(b"movi") + 4)
        frame = 0
        while frame <= max(wanted):
            chunk = movie.read(8)
            if len(chunk) != 8:
                break
            tag, size = struct.unpack("<4sI", chunk)
            if tag in (b"00dc", b"00db"):
                if frame in wanted:
                    result[frame] = movie.read(size)
                else:
                    movie.seek(size, 1)
                frame += 1
            else:
                movie.seek(size, 1)
            movie.seek(size & 1, 1)
    return result


def calibrate(candidate: dict, cache: dict) -> dict:
    if not candidate.get("requires_frame_calibration"):
        return candidate
    movie_path = candidate["media_path"]
    if movie_path not in cache:
        from PIL import Image, ImageChops, ImageStat
        manifest = load(ROOT / candidate["manifest_path"])
        takes = manifest.get("takes", [])
        priority = {name: n for n, name in enumerate(["flight", "impact", "paid_contact", "peak", "contact", "release", "gather", "opening"])}
        samples = []
        for take in takes:
            for sample in take.get("samples", []):
                png = ROOT / candidate["manifest_path"]
                png = png.parent / sample.get("png", "")
                if png.is_file() and isinstance(sample.get("draw"), int):
                    samples.append((priority.get(sample.get("beat"), 99), sample["draw"], png))
        samples.sort(key=lambda row: (row[0], row[1]))
        samples = samples[:3]
        if not samples:
            raise ValueError("No saved rendered landmark for frame calibration")
        offsets = range(-4, 5)
        wanted = {draw + offset for _, draw, _ in samples for offset in offsets if draw + offset >= 0}
        decoded = avi_frames(ROOT / movie_path, wanted)
        scores = {offset: 0.0 for offset in offsets}
        for _, draw, png in samples:
            with Image.open(png) as image:
                reference = image.convert("RGB").resize((256, 160))
            for offset in offsets:
                data = decoded.get(draw + offset)
                if data is None:
                    scores[offset] = float("inf")
                    continue
                with Image.open(io.BytesIO(data)) as image:
                    test = image.convert("RGB").resize(reference.size)
                scores[offset] += sum(ImageStat.Stat(ImageChops.difference(reference, test)).mean) / 3.0
        ordered = sorted(scores, key=scores.get)
        best = ordered[0]
        if not scores[best] < 12.0 * len(samples):
            raise ValueError("Saved frames do not match the indexed AVI near their draw numbers")
        margin = scores[ordered[1]] - scores[best]
        if margin < 0.00001:
            raise ValueError("Saved landmarks are ambiguous between encoded frames")
        cache[movie_path] = {"offset": best, "method": "nearest decoded MJPEG frame at three saved rendering landmarks",
                             "scores": {str(k): v for k, v in scores.items()}, "margin": margin,
                             "landmarks": [{"draw": draw, "png": rel(png)} for _, draw, png in samples]}
    row = dict(candidate)
    evidence = cache[movie_path]
    offset = evidence["offset"]
    row["start_frame"] += offset
    row["end_frame_exclusive"] += offset
    row["requires_frame_calibration"] = False
    row["frame_calibration"] = evidence
    row["frame_basis"] = "encoded_movie_measured_from_saved_render_landmarks"
    return row


def new_recordings(captures: Path, catalogs: dict[str, dict]) -> list[dict]:
    candidates = []
    ability = {row["capture_id"]: key for key, row in catalogs.items() if row["capture_kind"] in ("player_ability", "proc_visual")}
    for path in sorted(captures.rglob("manifest.json")):
        data = load(path)
        if data.get("batch_manifest"):
            continue # The complete calibrated batch already owns these frames.
        source_path = path.parent / "source.json"
        source = load(source_path) if source_path.is_file() else {}
        media = Path(data.get("media_path", "rehearsal.avi"))
        # Launchers write repository-relative paths; bare filenames are manifest-local.
        movie = (path.parent if media.parent == Path(".") else ROOT) / media
        if not movie.is_file():
            continue
        for row in data.get("cases", data.get("takes", [])):
            if row.get("errors") or (row.get("status") and row["status"] != "captured"):
                continue
            key = row.get("catalog_key", ability.get(row.get("id")))
            if key not in catalogs:
                continue
            first = row.get("start_frame", row.get("start_draw", row.get("press_draw")))
            end = row.get("end_frame_exclusive", row.get("end_draw", -1) + 1)
            if first is None or end <= first:
                continue
            project = source.get("project")
            historical = {}
            if project:
                stamp = Path(project) / "history-source.json"
                if stamp.is_file():
                    historical = load(stamp)
                    historical = {key: historical[key] for key in ("key", "label", "origin", "frozen_at", "source_fingerprint") if key in historical}
                    historical["manifest_path"] = rel(stamp)
            profile = (data.get("source_profile") or source.get("profile") or historical.get("key")
                       or source.get("pck_sha256") or str(path.parent.relative_to(captures)))
            candidates.append({"catalog_key": key, "source_profile": profile,
                               "design_group_hint": historical.get("source_fingerprint", source.get("pck_sha256", profile)),
                               "media_path": rel(movie), "manifest_path": rel(path), "view": row.get("view", "historical_fixture"),
                               "start_frame": first, "end_frame_exclusive": end, "fps": data.get("fps", 60),
                               "requires_frame_calibration": bool(row.get("requires_frame_calibration", data.get("requires_frame_calibration", "draw_offset" not in data and "start_frame" not in row))),
                               "source_project": project, "source_pack": source.get("pack"), "source_stamp": source,
                               "historical_source": historical, "provenance": rel(source_path),
                               "capture_mode": row.get("capture_mode", "performed_gameplay"),
                               "events": row.get("events", []), "notes": row.get("notes", ""),
                               "version_label": historical.get("label", profile)})
    return candidates


def preference(row: dict) -> tuple:
    view = row.get("view", "")
    rank = {"energy": 0, "three_quarter": 1, "three_quarter_neutral_fixture": 1, "owner_and_replica": 1,
            "side": 2, "shoulder": 3, "historical_campaign_camera": 2}
    return (row.get("capture_mode", "").startswith("retained_motion_unverified"), rank.get(view, 5),
            -(row["end_frame_exclusive"] - row["start_frame"]), row["media_path"])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", type=Path, default=WORK)
    parser.add_argument("--captures", type=Path, default=ROOT / ".runtime/attack-history-review/captures/final")
    parser.add_argument("--out", type=Path, default=WORK / "montage_plan.json")
    parser.add_argument("--calibrate", action="store_true")
    args = parser.parse_args()
    work = args.work.resolve()
    entries = []
    candidates = []
    for kind in ["player", "enemy"]:
        entries += load(work / f"{kind}_catalog.json")["entries"]
        candidates += load(work / f"{kind}_candidates.json")["candidates"]
    extra_catalog = work / "extra_catalog.json"
    if extra_catalog.exists(): entries += load(extra_catalog)["entries"]
    extra_candidates = work / "extra_candidates.json"
    if extra_candidates.exists(): candidates += load(extra_candidates)["candidates"]
    catalogs = {row["key"]: row for row in entries}
    if len(catalogs) != len(entries):
        raise ValueError("Catalog keys collide")
    proc_map = work / "proc_visual_map.json"
    if proc_map.exists():
        for mapping in load(proc_map)["mod_rows"]:
            entry = catalogs[mapping["catalog_key"]]
            entry["coverage_kind"] = mapping["status"]
            entry["visual_aliases"] = (["shared.proc." + name for name in mapping["visual_families"]]
                                       or mapping["attack_aliases"])
            entry["recording_required"] = mapping["status"] not in ("ready_false_no_footage", "damage_clock_no_authored_visual")
    candidates += new_recordings(args.captures, catalogs)
    identity_path = work / "stable_ids.json"
    registry = load(identity_path) if identity_path.exists() else {"attacks": {}, "versions": {}}
    sides = {"player": 0, "enemy": 1, "shared": 2}
    categories = {"ability": 0, "consumable": 1, "attack": 2, "proc": 3}
    ordered = sorted(entries, key=lambda row: (sides[row["side"]], categories[row["category"]], row["name"], row["key"]))
    for entry in ordered:
        if entry["key"] not in registry["attacks"]:
            registry["attacks"][entry["key"]] = f"A{len(registry['attacks'])+1:03d}"
        entry["attack_id"] = registry["attacks"][entry["key"]]
    calibration_path = work / "frame_calibration.json"
    calibration = load(calibration_path) if calibration_path.exists() else {}
    media = {}
    index_path = work / "recording_index.json"
    if index_path.exists():
        media = {row["media_path"]: row for row in load(index_path)["media"]}
    groups: dict[tuple[str, str], list[dict]] = {}
    pending = []
    rejected_alternatives = []
    byte_aliases = {}
    for raw in candidates:
        row = dict(raw)
        key = row.get("catalog_key")
        if key not in catalogs:
            pending.append({"candidate": row, "reason": "unmapped_catalog_key"})
            continue
        if "comparison" in row.get("capture_mode", ""):
            rejected_alternatives.append(row)
            continue
        path = row.get("media_path")
        sequence = row.get("media_kind") == "image_sequence"
        if not path or (not sequence and not (ROOT / path).is_file()):
            pending.append({"catalog_key": key, "candidate": row, "reason": "recorded_media_missing"})
            continue
        if row.get("timing_verified") is False or row.get("fps") is None:
            pending.append({"catalog_key": key, "candidate": row, "reason": "recording_cadence_unverified"})
            continue
        if row.get("requires_frame_calibration"):
            if not args.calibrate:
                pending.append({"catalog_key": key, "candidate": row, "reason": "frame_calibration_required"})
                continue
            try:
                row = calibrate(row, calibration)
            except (ValueError, KeyError, FileNotFoundError) as error:
                pending.append({"catalog_key": key, "candidate": row, "reason": "frame_calibration_failed", "detail": str(error)})
                continue
        first, end = row.get("start_frame"), row.get("end_frame_exclusive")
        if not isinstance(first, int) or not isinstance(end, int) or not 0 <= first < end:
            pending.append({"catalog_key": key, "candidate": row, "reason": "invalid_frame_interval"})
            continue
        profile = str(row.get("design_group_hint") or row.get("source_profile") or path)
        byte_key = (key, media.get(path, {}).get("sha256", path), first, end, str(row["fps"]))
        group_key = (key, profile)
        if byte_key in byte_aliases:
            group_key = byte_aliases[byte_key]
        else:
            byte_aliases[byte_key] = group_key
        groups.setdefault(group_key, []).append(row)
    versions = []
    for (key, identity), choices in sorted(groups.items()):
        choices.sort(key=preference)
        row = choices[0]
        catalog = catalogs[key]
        attack_id = registry["attacks"][key]
        lookup = key + "|" + identity
        if lookup not in registry["versions"]:
            used = [v for k, v in registry["versions"].items() if k.startswith(key + "|")]
            registry["versions"][lookup] = f"{attack_id}-V{len(used)+1:02d}"
        identifier = registry["versions"][lookup]
        label = row.get("version_label") or row.get("source_profile", identity)
        label = label.removeprefix("recorded-").removeprefix("retained-")
        if row.get("view") == "motion":
            label += " / animation only, VFX hidden"
        elif row.get("capture_mode") == "historical_presentation_preview":
            label += " / presentation preview"
        record = {"kind": "sequence" if row.get("media_kind") == "image_sequence" else "video",
                  "path": row["media_path"], "fps": row["fps"], "start_frame": row["start_frame"],
                  "end_frame_exclusive": row["end_frame_exclusive"]}
        if row.get("crop"): record["crop"] = row["crop"]
        source = {"key": row.get("source_profile", identity), "label": label,
                  "commit": row.get("source_commit"), "project": row.get("source_project"), "pack": row.get("source_pack"),
                  "provenance": row.get("provenance"), "stamp": {k: v for k, v in (row.get("source_stamp") or {}).items() if k != "files"},
                  "historical_snapshot": row.get("historical_source"), "evidence": row.get("evidence", []),
                  "source_identity_status": row.get("source_identity_status", "captured_source_metadata")}
        versions.append({"id": identifier, "attack_id": attack_id, "catalog_key": key,
                         "name": catalog["name"], "side": catalog["side"], "category": catalog["category"],
                         "version_label": label, "source": source, "recording": record,
                         "capture_mode": row.get("capture_mode", "historical_recording"), "view": row.get("view"),
                         "notes": row.get("notes", ""), "frame_calibration": row.get("frame_calibration"),
                         "alternatives": choices[1:]})
    versions.sort(key=lambda row: (int(row["attack_id"][1:]), int(row["id"].split("-V")[1])))
    present = {row["catalog_key"] for row in versions}
    covered = set(present)
    for _ in range(len(ordered)):
        inherited = {row["key"] for row in ordered if row.get("visual_aliases")
                     and all(key in covered for key in row["visual_aliases"])}
        if inherited <= covered:
            break
        covered.update(inherited)
    for entry in ordered:
        entry["resolved_visuals"] = [registry["attacks"][key] for key in entry.get("visual_aliases", []) if key in registry["attacks"]]
    uncovered = [row["key"] for row in ordered if row["key"] not in covered and row.get("recording_required", True)]
    gaps = [{"catalog_key": key, "attack_id": registry["attacks"][key], "reason": "No calibrated moving footage selected yet"} for key in uncovered]
    plan = {"schema": 1, "catalog": ordered, "versions": versions, "gaps": gaps,
            "provenance_policy": "Recorded source cohorts remain separate when exact historical implementation identity cannot be proven; camera alternatives and exact byte copies are retained as alternatives.",
            "pending_candidate_count": len(pending), "published_comparison_alternatives": len(rejected_alternatives)}
    save(identity_path, registry)
    save(calibration_path, calibration)
    save(work / "pending_recordings.json", {"schema": 1, "pending": pending, "uncovered_catalog_keys": uncovered})
    save(args.out, plan)
    print(f"HISTORY_PLAN catalog={len(ordered)} versions={len(versions)} covered={len(present)} pending={len(pending)} uncovered={len(uncovered)} output={args.out}")


if __name__ == "__main__":
    main()
