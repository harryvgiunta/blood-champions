#!/usr/bin/env python3
"""Read-only historical source/footage inventory; writes only the three review indexes.

No Godot execution, frame decoding, checkout, or source reconstruction. Metadata scans
are bounded to this repository and prune engine caches, installations and downloads.
AVI headers supply cheap frame counts; ffprobe is optional and budgeted. Driver hashes
identify capture fixtures, NEVER gameplay revisions. Draw offsets already applied by
spell_rehearsal.py are retained, not applied twice.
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
import shutil
import struct
import subprocess

SCHEMA = 1
VIDEOS = {".avi", ".mp4", ".mkv", ".mov", ".webm", ".m4v"}
IMAGES = {".png", ".jpg", ".jpeg", ".webp"}
SKIP = {".git", ".godot", ".omp", "__pycache__", "node_modules", ".venv", "venv",
        "godot", "nvidia", "release-tools", "templates", "downloads", "source-downloads",
        "asset-downloads", "blender", "ffmpeg", "attack-history-review"}
METADATA_PRUNE = {"assets", "scripts", "shaders", "scenes", "tools", "tests", "docs"}
VISUAL_ROOTS = ("scripts", "shaders", "scenes", "assets/vfx")
KNOWN_COMMITS = ("3d887df", "532c67d", "342b07c", "1f4462e", "e11b006", "36331df",
                 "14e3b88", "9c05fe3", "bf08f64", "9a80ce3", "7ea201f")
PRIORITY = ("blood", "maw", "elite", "distinct-spells", "vfx-final", "vfx-gold", "kinetics-hostile",
            "ability-energy", "ability-remake", "volume", "spell")


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def stable_key(prefix: str, value: str) -> str:
    return prefix + "-" + re.sub(r"[^a-zA-Z0-9_.-]+", "-", value).strip("-")


def linked(path: Path) -> bool:
    return path.is_symlink() or bool(getattr(path.lstat(), "st_file_attributes", 0) & 0x400)


def iso(timestamp: float) -> str:
    return datetime.fromtimestamp(timestamp, timezone.utc).isoformat()


class Inventory:
    def __init__(self, root: Path, probe_limit: int):
        self.root = root.resolve()
        self.probe_limit = probe_limit
        self.profiles = []
        self.recordings = []
        self.metadata = []
        self.errors = []
        self.boundaries = []
        self.folders = {}
        self.video_paths = []
        self.videos_by_dir = defaultdict(list)
        self.projects = [self.root]
        self.packs = []
        self.json_paths = []
        self.image_sequences = []
        self.source_by_dir = {}
        self.profile_by_dir = {}
        self.pack_by_path = {}
        self.pack_by_hash = defaultdict(list)
        self.project_by_path = {}
        self.media = {}
        self.probe_count = 0
        self.ffprobe = shutil.which("ffprobe")

    def rel(self, path: Path) -> str:
        return path.relative_to(self.root).as_posix() or "."

    def contained(self, path: Path) -> bool:
        return path.resolve().is_relative_to(self.root)

    def error(self, path, exc):
        self.errors.append({"path": str(path), "error": str(exc)})

    def git(self, *args: str) -> str:
        result = subprocess.run(["git", "-C", str(self.root), *args], capture_output=True,
                                encoding="utf-8", errors="replace", timeout=30)
        if result.returncode:
            raise RuntimeError(result.stderr.strip())
        return result.stdout

    def scan(self):
        # All retained top-level runtime folders, not a hand-picked history shortlist.
        for name in (".runtime", "dist", "media", "playtest"):
            base = self.root / name
            if not base.is_dir():
                continue
            for directory, dirs, files in os.walk(base, followlinks=False):
                folder = Path(directory)
                keep = []
                for child in sorted(dirs):
                    path = folder / child
                    if linked(path):
                        self.boundaries.append({"path": self.rel(path), "target": str(path.resolve()),
                                                "reason": "symlink_or_junction_not_traversed"})
                    elif child.lower() in SKIP or child.lower() in METADATA_PRUNE:
                        continue
                    else:
                        keep.append(child)
                dirs[:] = keep
                relative = self.rel(folder)
                parts = Path(relative).parts
                top = "/".join(parts[:2]) if parts[0] == ".runtime" and len(parts) > 1 else parts[0]
                stats = self.folders.setdefault(top, Counter())
                stats["directories"] += 1
                numbered_images = defaultdict(list)
                for name in sorted(files):
                    path = folder / name
                    suffix = path.suffix.lower()
                    stats["files"] += 1
                    if linked(path):
                        self.boundaries.append({"path": self.rel(path), "target": str(path.resolve()),
                                                "reason": "linked_file_not_read"})
                        continue
                    if name == "project.godot":
                        self.projects.append(folder)
                        stats["projects"] += 1
                    elif suffix == ".pck":
                        self.packs.append(path)
                        stats["packs"] += 1
                    elif suffix in VIDEOS:
                        self.video_paths.append(path)
                        self.videos_by_dir[folder].append(path)
                        stats["videos"] += 1
                    elif suffix == ".json":
                        self.json_paths.append(path)
                        stats["json"] += 1
                    elif suffix in IMAGES:
                        stats["stills"] += 1
                        match = re.fullmatch(r"(.+?)([_-])(\d{3,})(\.[^.]+)", name)
                        if match:
                            numbered_images[(match[1], match[2], len(match[3]), match[4])].append(int(match[3]))
                for (prefix, separator, width, suffix), numbers in numbered_images.items():
                    if len(numbers) >= 10:
                        numbers.sort()
                        self.image_sequences.append({"directory": relative,
                            "pattern": f"{prefix}{separator}%0{width}d{suffix}",
                            "first_index": numbers[0], "last_index": numbers[-1], "image_count": len(numbers),
                            "contiguous": len(numbers) == numbers[-1] - numbers[0] + 1,
                            "fps": None, "status": "still_sequence_not_claimed_as_encoded_motion",
                            "notes": "Cadence requires source evidence before encoding."})

    def load(self, path: Path):
        try:
            return json.loads(path.read_text(encoding="utf-8-sig"))
        except (OSError, UnicodeError, ValueError) as exc:
            self.error(self.rel(path), exc)
            return None

    def resolve_reference(self, value, parent: Path | None = None):
        if not isinstance(value, str) or not value:
            return None
        # Provenance may have been captured on Windows even when indexed elsewhere.
        value = value.replace("\\", "/")
        root_text = self.root.as_posix()
        if value.lower().startswith(root_text.lower() + "/"):
            path = self.root / value[len(root_text) + 1:]
        elif value.lower() == root_text.lower():
            path = self.root
        elif re.match(r"^[A-Za-z]:/", value) or value.startswith("/"):
            return None  # Never follow external historical source paths.
        else:
            path = (parent or self.root) / value
        return path if self.contained(path) else None

    def source_files(self, project: Path):
        entries = {}
        links = []
        # Inspect root link boundaries, including .godot, without traversing them.
        for child in project.iterdir():
            if linked(child):
                links.append({"path": self.rel(child), "target": str(child.resolve()),
                              "mutable_target": True, "traversed": False})
        for relative in VISUAL_ROOTS:
            base = project / relative
            if not base.is_dir() or any(linked(p) for p in [base, *list(base.parents)[:len(Path(relative).parts)-1]]):
                continue
            for directory, dirs, files in os.walk(base, followlinks=False):
                folder = Path(directory)
                kept = []
                for name in sorted(dirs):
                    path = folder / name
                    if linked(path):
                        links.append({"path": self.rel(path), "target": str(path.resolve()),
                                      "mutable_target": True, "traversed": False})
                    elif name.lower() not in SKIP and name.lower() not in {"source", "sources", "downloads"}:
                        kept.append(name)
                dirs[:] = kept
                for name in sorted(files):
                    path = folder / name
                    if path.suffix in {".import", ".uid"}:
                        continue
                    if linked(path):
                        links.append({"path": self.rel(path), "target": str(path.resolve()),
                                      "mutable_target": True, "traversed": False})
                        continue
                    # scripts/scenes/shaders are small; VFX resources include authored meshes.
                    data = path.read_bytes()
                    key = path.relative_to(project).as_posix()
                    entries[key] = {"sha256": hashlib.sha256(data).hexdigest(),
                                    "git_blob_sha1": hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest(),
                                    "bytes": len(data)}
        config = project / "project.godot"
        if config.is_file() and not linked(config):
            entries["project.godot"] = {"sha256": digest(config), "bytes": config.stat().st_size}
        signature = hashlib.sha256(json.dumps({k: v["sha256"] for k, v in sorted(entries.items())},
                                               sort_keys=True).encode()).hexdigest()
        return entries, links, signature

    def index_sources(self):
        for project in sorted(set(self.projects)):
            relative = self.rel(project)
            files, links, signature = self.source_files(project)
            key = "working-tree" if project == self.root else stable_key("project", relative)
            revision_file = project / "revision.txt"
            evidence = [{"path": relative + "/project.godot" if relative != "." else "project.godot"}]
            commit = None
            if revision_file.is_file() and not linked(revision_file):
                declared = revision_file.read_text().strip()
                evidence.append({"path": self.rel(revision_file), "declared_revision": declared,
                                 "status": "declared_not_proof_of_unchanged_snapshot"})
                if re.fullmatch(r"[0-9a-f]{40}", declared):
                    commit = declared
            profile = {"key": key, "kind": "working_tree" if relative == "." else "saved_project",
                       "commit": commit, "date": iso((project / "project.godot").stat().st_mtime),
                       "date_basis": "project_file_mtime_not_capture_time", "project_path": relative,
                       "pack_path": None, "label": "Current custom/stock compositions" if relative == "." else relative,
                       "evidence": evidence, "source_asset_links": links, "source_files": files,
                       "source_fingerprint_sha256": signature,
                       "fingerprint_scope": list(VISUAL_ROOTS) + ["project.godot"],
                       "capture_only": bool(links), "exact_historical_source": False,
                       "availability": "mutable_working_tree" if relative == "." else
                           ("partial_snapshot_linked_resources" if links else "retained_snapshot_unverified_dependencies"),
                       "notes": "Fingerprint is source/VFX evidence, not a full project dependency seal. "
                                "Linked resources and unindexed character/world assets can change independently. "
                                "No old recording is attributed to this present snapshot by path alone."}
            self.profiles.append(profile)
            self.project_by_path[relative] = profile
        for path in sorted(self.packs):
            sha = digest(path)
            relative = self.rel(path)
            profile = {"key": stable_key("pack", relative), "kind": "pack", "commit": None,
                       "date": iso(path.stat().st_mtime), "date_basis": "file_mtime",
                       "project_path": None, "pack_path": relative, "label": relative,
                       "pck_sha256": sha, "bytes": path.stat().st_size, "source_asset_links": [],
                       "capture_only": False, "availability": "retained_pack",
                       "evidence": [{"path": relative, "sha256": sha}],
                       "notes": "Exact retained bytes; runtime compatibility and historical identity require capture hash match. "
                                "Pack not launched or extracted by this inventory."}
            self.profiles.append(profile)
            self.pack_by_path[relative] = profile
            self.pack_by_hash[sha].append(profile)
        try:
            lines = self.git("log", "--all", "--format=%H%x09%aI%x09%s", "--", *VISUAL_ROOTS).splitlines()
            known = {line.split("\t")[0] for line in lines}
            for short in KNOWN_COMMITS:
                if not any(commit.startswith(short) for commit in known):
                    lines.extend(self.git("show", "-s", "--format=%H%x09%aI%x09%s", short).splitlines())
            seen = set()
            for line in lines:
                commit, date, subject = line.split("\t", 2)
                if commit in seen:
                    continue
                seen.add(commit)
                tree = self.git("ls-tree", "-r", commit, "--", *VISUAL_ROOTS)
                blobs = {}
                for entry in tree.splitlines():
                    header, path = entry.split("\t", 1)
                    mode, kind, oid = header.split()
                    if kind == "blob":
                        blobs[path] = oid
                source_matches = []
                for project in self.project_by_path.values():
                    comparable = {p: v["git_blob_sha1"] for p, v in project["source_files"].items()
                                  if "git_blob_sha1" in v}
                    matches = [p for p, sha in comparable.items() if blobs.get(p) == sha]
                    if matches:
                        source_matches.append({"profile": project["key"], "matched_files": len(matches),
                            "compared_files": len(comparable),
                            "all_indexed_files_match": comparable == blobs,
                            "status": "file_hash_overlap_not_complete_project_equivalence"})
                self.profiles.append({"key": "git-" + commit[:12], "kind": "git", "commit": commit,
                    "date": date, "project_path": None, "pack_path": None, "label": subject,
                    "evidence": [{"git_tree": self.git("rev-parse", commit + "^{tree}").strip()}],
                    "source_blob_oids": blobs, "snapshot_file_matches": source_matches,
                    "source_asset_links": [], "capture_only": False, "availability": "git_objects_retained",
                    "notes": "Recoverable committed native/pre-foundation source. No footage is implied. "
                             "Commit identity does not include uncommitted shared-mesh/custom compositions."})
        except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
            self.error("git visual history", exc)

    def capture_profile(self, folder: Path, source=None, evidence_path=None):
        relative = self.rel(folder)
        if relative in self.profile_by_dir:
            return self.profile_by_dir[relative]
        source = source if isinstance(source, dict) else {}
        raw_pack = source.get("pack")
        if not raw_pack and isinstance(source.get("source"), str) and source["source"].lower().endswith(".pck"):
            raw_pack = source["source"]
        command = source.get("cmd", [])
        if not raw_pack and isinstance(command, list) and "--main-pack" in command:
            position = command.index("--main-pack") + 1
            if position < len(command):
                raw_pack = command[position]
        raw_project = source.get("project")
        sha = source.get("pck_sha256") or source.get("pack_sha256")
        pack_path = self.resolve_reference(raw_pack)
        project_path = self.resolve_reference(raw_project)
        candidates = self.pack_by_hash.get(sha, []) if sha else []
        relation = "recording_only_no_source_stamp" if not source else "capture_fixture_or_path_only"
        matching = []
        if candidates:
            relation = "exact_recorded_pack_hash"
            matching = [p["key"] for p in candidates]
        elif sha:
            relation = "recorded_pack_hash_not_retained"
        elif pack_path and self.rel(pack_path) in self.pack_by_path:
            relation = "declared_pack_path_hash_unproven"
        elif project_path and self.rel(project_path) in self.project_by_path:
            relation = "declared_project_path_mutable_unproven"
        partial_hash_matches = []
        hashes = source.get("working_files_sha256", {})
        if isinstance(hashes, dict) and hashes:
            for profile in self.project_by_path.values():
                matches = [p for p, h in hashes.items() if profile["source_files"].get(p, {}).get("sha256") == h]
                if matches:
                    partial_hash_matches.append({"profile": profile["key"], "matched_paths": matches,
                                                  "declared_paths": len(hashes), "complete_project_match": False})
        links = []
        if project_path and self.rel(project_path) in self.project_by_path:
            links = self.project_by_path[self.rel(project_path)]["source_asset_links"]
        key = stable_key("capture", relative)
        profile = {"key": key, "kind": "recorded_source", "commit": source.get("commit"),
            "date": iso(evidence_path.stat().st_mtime) if evidence_path else None,
            "date_basis": "metadata_file_mtime_not_guaranteed_capture_time", "project_path": raw_project,
            "pack_path": raw_pack, "label": relative, "source_stamp": source,
            "evidence": [{"path": self.rel(evidence_path), "sha256": digest(evidence_path)}] if evidence_path else [],
            "provenance_status": relation, "matching_source_profiles": matching,
            "partial_file_hash_matches": partial_hash_matches, "source_asset_links": links,
            "capture_only": not bool(candidates),
            "availability": "exact_pack_recoverable" if candidates else "capture_evidence_only_source_unsealed",
            "notes": "A capture group is NOT automatically a unique design revision. Driver hashes are fixture hashes, "
                     "not game source hashes. Same project path or date cannot establish identical historical art."}
        self.profiles.append(profile)
        self.profile_by_dir[relative] = profile
        return profile

    def avi_info(self, path: Path):
        with path.open("rb") as stream:
            header = stream.read(65536)
        pos = header.find(b"avih")
        if header[:4] == b"RIFF" and header[8:12] == b"AVI " and 0 <= pos <= len(header) - 64:
            fields = struct.unpack_from("<14I", header, pos + 8)
            fps = 1000000 / fields[0] if fields[0] else None
            stream_pos = header.find(b"strh")
            if 0 <= stream_pos <= len(header) - 40 and header[stream_pos + 8:stream_pos + 12] == b"vids":
                scale, rate = struct.unpack_from("<II", header, stream_pos + 28)
                if scale:
                    fps = rate / scale
            return {"frame_count": fields[4], "fps": fps,
                    "width": fields[8], "height": fields[9], "metadata_basis": "AVI avih/strh headers; no decoding"}
        return {}

    def probe(self, path: Path):
        if not self.ffprobe or self.probe_count >= self.probe_limit:
            return {}
        self.probe_count += 1
        try:
            run = subprocess.run([self.ffprobe, "-v", "error", "-select_streams", "v:0", "-show_entries",
                "stream=nb_frames,avg_frame_rate,r_frame_rate,width,height,duration:format=duration", "-of", "json", str(path)],
                capture_output=True, text=True, timeout=10)
            if run.returncode:
                raise ValueError(run.stderr.strip())
            obj = json.loads(run.stdout)
            stream = obj.get("streams", [{}])[0]
            rate = stream.get("avg_frame_rate", "0/0")
            n, d = map(int, rate.split("/"))
            frames = stream.get("nb_frames")
            return {"frame_count": int(frames) if frames and frames.isdigit() else None,
                    "fps": n / d if d else None, "fps_rational": rate,
                    "width": stream.get("width"), "height": stream.get("height"),
                    "duration_s": stream.get("duration") or obj.get("format", {}).get("duration"),
                    "metadata_basis": "ffprobe container metadata; no count_frames or decoding"}
        except (OSError, ValueError, subprocess.TimeoutExpired, IndexError) as exc:
            self.error(self.rel(path), exc)
            return {}

    def add_video(self, path: Path, manifest=None):
        relative = self.rel(path)
        if relative not in self.media:
            stat = path.stat()
            info = {"media_path": relative, "bytes": stat.st_size, "mtime": iso(stat.st_mtime),
                    "frame_count": None, "fps": None, "metadata_basis": "not_probed", "sha256": None}
            if path.suffix.lower() == ".avi":
                info.update(self.avi_info(path))
            self.media[relative] = info
        info = self.media[relative]
        if manifest:
            if manifest.get("movie_frames") is not None:
                info.update(frame_count=manifest["movie_frames"], metadata_basis="manifest.movie_frames")
            if manifest.get("fps") is not None:
                info["fps"] = manifest["fps"]
        return info

    def find_video(self, folder: Path, row=None):
        row = row or {}
        for key in ("movie", "video", "media_path", "file"):
            path = self.resolve_reference(row.get(key), folder)
            if path and path.suffix.lower() in VIDEOS and path.is_file():
                return path
        videos = self.videos_by_dir.get(folder, [])
        rehearsal = next((p for p in videos if p.name == "rehearsal.avi"), None)
        return rehearsal or (videos[0] if len(videos) == 1 else None)

    def candidate(self, profile, manifest_path, row, index, video, manifest):
        info = self.add_video(video, manifest) if video else {}
        capture_id = row.get("id") or row.get("action")
        offset = manifest.get("draw_offset")
        start = row.get("start_frame", row.get("start_draw"))
        press = row.get("press_frame", row.get("press_draw"))
        end = row.get("end_frame", row.get("end_draw"))
        self.recordings.append({"key": stable_key("take", self.rel(manifest_path)) + "-" + str(index),
            "catalog_key": None, "capture_id": capture_id, "catalog_match_status": "await_catalog_mapping",
            "source_profile": profile["key"], "media_path": self.rel(video) if video else None,
            "manifest_path": self.rel(manifest_path), "manifest_pointer": "/takes/" + str(index),
            "take_id": row.get("take_id", capture_id), "take_index": index,
            "view": row.get("view"), "start_frame": start, "press_frame": press, "end_frame": end,
            "end_frame_exclusive": row.get("end_frame_exclusive", end + 1 if "end_draw" in row and isinstance(end, int) else None),
            "end_inclusive": True if "end_draw" in row else None, "draw_offset": offset,
            "capture_mode": "retained_motion_unclassified" if video else "metadata_or_stills_only",
            "frame_coordinate_system": "encoded_frames_already_offset" if offset is not None else
                ("manifest_draw_indices_unverified_video_alignment" if "press_draw" in row else "manifest_native_unknown"),
            "fps": info.get("fps", manifest.get("fps")), "frame_count": info.get("frame_count"),
            "start_tick": row.get("start_tick"), "end_tick": row.get("end_tick"),
            "source_commit": profile.get("commit"), "source_project": profile.get("project_path"),
            "source_pack": profile.get("pack_path"), "provenance": profile.get("provenance_status"),
            "owners": {k: row[k] for k in ("main", "off", "weapon", "action", "rank") if k in row},
            "events": row.get("events", []), "samples": row.get("samples", []),
            "availability": "recorded_motion" if video else "metadata_or_stills_only_no_video",
            "notes": "Offsets are never inferred from physics ticks; missing start/end/alignment stays unknown."})

    def index_recordings(self):
        documents = {}
        # Parse manifests first. Other small JSONs are retained as metadata, not confused
        # with performed takes merely because they contain a global ability catalog.
        for path in sorted(self.json_paths):
            important = path.name in {"source.json", "manifest.json", "frames.json"} or path.parent == self.root / "media"
            if not important:
                continue
            obj = self.load(path)
            if not isinstance(obj, dict):
                continue
            documents[path] = obj
            self.metadata.append({"path": self.rel(path), "sha256": digest(path), "keys": sorted(obj),
                                  "bytes": path.stat().st_size})
            if path.name == "source.json":
                self.source_by_dir[path.parent] = (obj, path)
        for path, obj in documents.items():
            if path.name == "source.json":
                self.capture_profile(path.parent, obj, path)
                continue
            source, evidence = self.source_by_dir.get(path.parent, ({}, None))
            if not source and any(k in obj for k in ("pack_sha256", "fixture_sha256")):
                source, evidence = {k: v for k, v in obj.items() if k != "cases"}, path
            if path.name == "manifest.json":
                profile = self.capture_profile(path.parent, source, evidence)
                rows = obj.get("takes", obj.get("cases", []))
                if not isinstance(rows, list):
                    continue
                for index, row in enumerate(rows):
                    if not isinstance(row, dict):
                        continue
                    self.candidate(profile, path, row, index, self.find_video(path.parent, row), obj)
                    if "takes" not in obj:
                        self.recordings[-1]["manifest_pointer"] = "/cases/" + str(index)
                        self.recordings[-1]["case_record"] = row.get("record")
            elif "chapters" in obj and isinstance(obj["chapters"], list):
                profile = self.capture_profile(path.parent / path.stem, {}, path)
                compilation = self.resolve_reference(obj.get("file"), path.parent)
                if compilation and compilation.is_file() and compilation.suffix.lower() in VIDEOS:
                    info = self.add_video(compilation)
                    info.update(frame_count=obj.get("frames"), fps=obj.get("fps"), metadata_basis="publication manifest")
                for index, row in enumerate(obj["chapters"]):
                    if not isinstance(row, dict):
                        continue
                    clip = self.resolve_reference(row.get("file"), path.parent)
                    video = clip if clip and clip.is_file() else compilation
                    if video and not video.is_file():
                        video = None
                    self.candidate(profile, path, row, index, video, obj)
                    candidate = self.recordings[-1]
                    candidate["manifest_pointer"] = "/chapters/" + str(index)
                    candidate["publication_chapter"] = row
                    candidate["compilation_media_path"] = self.rel(compilation) if compilation else None
                    candidate["compilation_start_frame"] = row.get("start_frame")
                    candidate["compilation_end_frame_exclusive"] = row.get("end_frame_exclusive")
                    candidate["view"] = row.get("view", obj.get("view"))
                    if video == clip:
                        candidate.update(start_frame=0, end_frame=None,
                            end_frame_exclusive=(row["end_frame_exclusive"] - row["start_frame"])
                                if "start_frame" in row and "end_frame_exclusive" in row else None,
                            frame_coordinate_system="local_published_clip; chapter_bounds_retained_separately")
                    else:
                        candidate["frame_coordinate_system"] = "publication_compilation_frames"
            elif path.name == "frames.json":
                profile = self.capture_profile(path.parent, source, evidence)
                video = self.find_video(path.parent)
                self.candidate(profile, path, {}, 0, video, {})
                self.recordings[-1].update(manifest_pointer="/", frame_markers=obj,
                    notes="Named frame markers are retained verbatim; no attack segment boundaries inferred.")
        used = {r["media_path"] for r in self.recordings if r["media_path"]}
        for path in sorted(self.video_paths):
            self.add_video(path)
            if self.rel(path) in used:
                continue
            source, evidence = self.source_by_dir.get(path.parent, ({}, None))
            profile = self.capture_profile(path.parent, source, evidence)
            self.recordings.append({"key": stable_key("video", self.rel(path)), "catalog_key": None,
                "capture_id": None, "filename_attack_hint": path.stem, "source_profile": profile["key"],
                "media_path": self.rel(path), "manifest_path": None, "take_id": None, "view": None,
                "start_frame": None, "press_frame": None, "end_frame": None,
                "end_frame_exclusive": None, "end_inclusive": None,
                "capture_mode": "retained_motion_unclassified",
                "fps": self.media[self.rel(path)]["fps"], "frame_count": self.media[self.rel(path)]["frame_count"],
                "source_commit": None, "source_project": profile.get("project_path"), "source_pack": profile.get("pack_path"),
                "provenance": profile.get("provenance_status"), "availability": "recorded_motion_unsegmented",
                "notes": "Filename is a search hint, not verified attack identity or source revision."})
        # Target selected important standalone MP4s only; AVI metadata is already cheap.
        unresolved = [p for p in self.video_paths if self.media[self.rel(p)]["frame_count"] is None]
        unresolved.sort(key=lambda p: (next((i for i, term in enumerate(PRIORITY) if term in self.rel(p)), 99), self.rel(p)))
        for path in unresolved[:self.probe_limit]:
            self.media[self.rel(path)].update(self.probe(path))
        for row in self.recordings:
            if row.get("media_path"):
                info = self.media[row["media_path"]]
                row["frame_count"] = info["frame_count"]
                row["fps"] = info["fps"] or row.get("fps")

    def duplicates(self):
        # Size -> bounded sample -> full byte hash only for plausible duplicate media.
        sizes = defaultdict(list)
        for path in self.video_paths:
            sizes[path.stat().st_size].append(path)
        exact = []
        for size, paths in sizes.items():
            if len(paths) < 2:
                continue
            samples = defaultdict(list)
            for path in paths:
                h = hashlib.sha256()
                with path.open("rb") as stream:
                    for position in sorted({0, max(0, size // 2 - 32768), max(0, size - 65536)}):
                        stream.seek(position)
                        h.update(stream.read(65536))
                samples[h.hexdigest()].append(path)
            for group in samples.values():
                if len(group) < 2:
                    continue
                hashes = defaultdict(list)
                for path in group:
                    sha = digest(path)
                    self.media[self.rel(path)]["sha256"] = sha
                    hashes[sha].append(self.rel(path))
                for sha, members in hashes.items():
                    if len(members) > 1:
                        exact.append({"sha256": sha, "media_paths": members, "classification": "byte_identical_recordings"})
        views = defaultdict(list)
        for row in self.recordings:
            if row.get("capture_id") and row.get("view"):
                views[(row["manifest_path"], str(row["capture_id"]), json.dumps(row.get("owners", {}), sort_keys=True))].append(row)
        camera = []
        for rows in views.values():
            if len({r["view"] for r in rows}) > 1:
                camera.append({"recording_keys": [r["key"] for r in rows], "capture_id": rows[0]["capture_id"],
                               "views": sorted({r["view"] for r in rows}), "classification": "same_manifest_camera_variations",
                               "notes": "Not separate design revisions; biome, action, or random differences may remain."})
        fingerprints = defaultdict(list)
        for profile in self.profiles:
            sha = profile.get("source_fingerprint_sha256") or profile.get("pck_sha256")
            if sha:
                fingerprints[(profile["kind"], sha)].append(profile["key"])
        return {"byte_identical_recordings": exact, "camera_variations": camera,
                "source_fingerprint_groups": [{"kind": kind, "sha256": sha, "profiles": members,
                    "notes": "Saved-project equality is only within the declared fingerprint scope."}
                    for (kind, sha), members in fingerprints.items() if len(members) > 1],
                "transcode_duplicates": "Not inferred; different encoding requires visual/content validation, not filenames."}

    def coverage(self, duplicates):
        kinds = Counter(p["kind"] for p in self.profiles)
        statuses = Counter(r["availability"] for r in self.recordings)
        stage_patterns = {
            "pre_foundation_native": ("reference-original", "blood-burst-proof", "blood-sheet-proof", "elite-film", "maw-film"),
            "ability_energy": ("ability-energy",), "ability_remake": ("ability-remake",),
            "volume": ("spell-volume-before", "volume-"), "kinetics": ("physics-art-before", "kinetics-"),
            "generic_shared_mesh_earlier_today": ("vfx-gold", "vfx-rollout", "vfx-final-catalog", "enemy-vfx"),
            "current_custom_stock": ("distinct-spells-proof", "jump-energy",),
        }
        stages = {}
        for name, patterns in stage_patterns.items():
            captures = [r for r in self.recordings if any(term in (r.get("manifest_path") or r.get("media_path") or "") for term in patterns)]
            stages[name] = {"path_evidence_patterns": list(patterns), "recording_records": len(captures),
                "video_files": sorted({r["media_path"] for r in captures if r.get("media_path")}),
                "source_profiles": sorted({r["source_profile"] for r in captures}),
                "classification_confidence": "archive_name_context_not_source_equivalence",
                "notes": "Historical family is an indexing aid. Exact source identity is recorded separately per profile."}
        stages["pre_foundation_native"]["git_profiles"] = [p["key"] for p in self.profiles if p["kind"] == "git"]
        stages["current_custom_stock"]["current_source_profile"] = "working-tree"
        shared = stages["generic_shared_mesh_earlier_today"]
        shared["retained_source_candidates"] = [p["key"] for p in self.profiles
            if p["kind"] in {"saved_project", "pack"}
            and any(term in (p.get("project_path") or p.get("pack_path") or "") for term in ("/vfx-", "/enemy-vfx"))]
        shared["source_status"] = "unverified_candidates" if shared["retained_source_candidates"] else "no_saved_project_or_pack_in_vfx_archives"
        shared["reconstruction_evidence"] = {
            "status": "parent_reported_not_read_or_reconstructed_by_scanner",
            "session": "01a25634-2d74", "evidence_kind": "earlier_main_session_reads_and_write_history",
            "delta_files": ["staff_ink.gd", "mesh_ability_vfx.gd", "flight_ribbon.gd", "staff_flight", "spell_signatures"],
            "notes": "Parent can recover exact prior texts in a private snapshot; adjacent Git is not a substitute."}
        blood = [r["key"] for r in self.recordings if any(word in (r.get("media_path") or r.get("manifest_path") or "").lower()
                    for word in ("blood", "maw", "brood"))]
        return {"schema": SCHEMA, "generated_at": iso(datetime.now().timestamp()),
            "counts": {"source_profiles": len(self.profiles), "source_kinds": dict(kinds),
                "recording_records": len(self.recordings), "recording_statuses": dict(statuses),
                "video_files": len(self.media), "metadata_files_parsed": len(self.metadata),
                "json_files_discovered": len(self.json_paths), "runtime_top_level_folders": sum(k.startswith(".runtime/") for k in self.folders),
                "exact_duplicate_groups": len(duplicates["byte_identical_recordings"]),
                "camera_variation_groups": len(duplicates["camera_variations"]), "ffprobe_calls": self.probe_count},
            "summary": "Inventoried retained projects, packs, Git visual revisions, capture manifests and standalone media. "
                       "No footage was rendered; metadata/stills-only captures are explicit. Mutable source paths and driver "
                       "hashes do not prove historical gameplay identity. Earlier shared-mesh and current custom/stock "
                       "families remain separate evidence groups, not fabricated Git revisions.",
            "historical_families": stages, "blood_spawn_priority": {
                "recording_search_candidates": blood,
                "still_sequences": [s for s in self.image_sequences if any(w in s["directory"] for w in ("blood", "brood", "maw"))],
                "notes": "Old blob rupture evidence must not be replaced by current effects. Blood-burst image sequence "
                         "and native Git/pack candidates remain fetchable; image sequence FPS is unknown unless independently established."},
            "unreachable_or_recording_only_profiles": [p["key"] for p in self.profiles if p.get("capture_only")],
            "folder_inventory": {k: dict(v) for k, v in sorted(self.folders.items())},
            "excluded_directory_names": sorted(SKIP | METADATA_PRUNE), "link_boundaries": self.boundaries,
            "limitations": ["No full asset dependency seal for saved projects; linked assets can be mutable.",
                "No frame decode: non-probed media may have unknown FPS/frame count.",
                "Physics ticks and unlabeled draw indices are not silently converted to video offsets.",
                "Global manifest catalog is not proof that every catalog entry was performed.",
                "Byte-identical recordings are certain duplicates; different encodes are not automatically duplicates.",
                "Metadata beyond selected manifests/source/frame/publication JSON is listed by path, not exhaustively interpreted.",
                "Filesystem timestamps describe retained files, not guaranteed capture dates.",
                "No historical source or footage is synthesized by this inventory."], "errors": self.errors}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--probe-limit", type=int, default=16,
                        help="maximum metadata-only ffprobe calls (0 disables)")
    args = parser.parse_args()
    if args.probe_limit < 0:
        parser.error("--probe-limit must be nonnegative")
    inventory = Inventory(args.repo, args.probe_limit)
    if not (inventory.root / "project.godot").is_file() or not (inventory.root / ".git").exists():
        parser.error("--repo must identify the Blood Champions repository")
    inventory.scan()
    inventory.index_sources()
    inventory.index_recordings()
    duplicates = inventory.duplicates()
    coverage = inventory.coverage(duplicates)
    out = inventory.root / ".runtime/attack-history-review/work"
    out.mkdir(parents=True, exist_ok=True)
    parsed_paths = {m["path"] for m in inventory.metadata}
    payloads = {
        "source_profiles.json": {"schema": SCHEMA, "repo": str(inventory.root),
            "profiles": inventory.profiles, "notes": "Machine keys only; final selection numbering belongs to the review integrator."},
        "recording_index.json": {"schema": SCHEMA, "recordings": inventory.recordings,
            "contract": "recordings contains contract candidates plus explicit missing-media rows; media indexes physical files. "
                        "end_frame_exclusive is populated for known inclusive end_draw values, without changing their coordinate system. "
                        "Only encoded_frames_already_offset and publication frame coordinates are proven video-aligned. "
                        "capture_mode=retained_motion_unclassified preserves authentic archived footage without asserting "
                        "controller execution or gameplay verification; metadata_or_stills_only is not motion. "
                        "New historical_presentation_preview captures must execute original revision VFX/timing and retain "
                        "their own explicit provenance; this scanner does not render or reclassify previews.",
            "media": list(inventory.media.values()), "metadata": inventory.metadata,
            "unparsed_json_paths": [inventory.rel(p) for p in inventory.json_paths
                                    if inventory.rel(p) not in parsed_paths],
            "still_sequences": inventory.image_sequences, "duplicates": duplicates},
        "history_coverage.json": coverage,
    }
    for filename, payload in payloads.items():
        (out / filename).write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(coverage["counts"], indent=2))
    print(coverage["summary"])
    print("Errors:", len(inventory.errors))
    for error in inventory.errors:
        print(json.dumps(error))


if __name__ == "__main__":
    main()
