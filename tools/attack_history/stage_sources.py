"""Freeze a historical Godot project for review without touching the working tree.

Copies are independent files, never hardlinks or junctions. Exact recovered
source files can replace paths during initial staging, before any destination
file exists. Git archives retain the historical asset set, not current assets.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parents[2]
DIRECTORIES = {"assets", "scripts", "shaders", "scenes", "tools"}
FILES = {"project.godot", "export_presets.cfg"}


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def copy_file(source: Path, target: Path) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)


def candidates(project: Path):
    for child in project.iterdir():
        if child.is_file() and (child.name in FILES or child.suffix == ".tscn"):
            yield child
        elif child.is_dir() and child.name in DIRECTORIES:
            for source in child.rglob("*"):
                if source.is_file() and "__pycache__" not in source.parts and "attack_history" not in source.parts:
                    yield source


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--project", type=Path)
    group.add_argument("--git")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--key", required=True)
    parser.add_argument("--label", required=True)
    parser.add_argument("--recovered", type=Path, help="Exact recovered files plus evidence.json")
    parser.add_argument("--cache", type=Path, help="Imported cache to copy; Godot may reimport changed historical sources privately")
    args = parser.parse_args()
    out = args.out.resolve()
    if out.exists() and any(out.iterdir()):
        raise ValueError(f"Refusing to overwrite an existing snapshot: {out}")
    out.mkdir(parents=True, exist_ok=True)
    overrides = {}
    evidence = None
    if args.recovered:
        recovered = args.recovered.resolve(strict=True)
        evidence = json.loads((recovered / "evidence.json").read_text(encoding="utf-8"))
        overrides = {path.relative_to(recovered).as_posix(): path for path in recovered.rglob("*")
                     if path.is_file() and path.name != "evidence.json"}
    copied = 0
    if args.project:
        project = args.project.resolve(strict=True)
        for source in candidates(project):
            key = source.relative_to(project).as_posix()
            if key in overrides:
                continue
            copy_file(source, out / key)
            copied += 1
        origin = {"kind": "frozen_project", "project": str(project)}
    else:
        sha = subprocess.check_output(["git", "rev-parse", args.git + "^{commit}"], cwd=ROOT, text=True).strip()
        top = subprocess.check_output(["git", "ls-tree", "--name-only", sha], cwd=ROOT, text=True).splitlines()
        selected = [name for name in top if name in DIRECTORIES or name in FILES or name.endswith(".tscn")]
        command = subprocess.Popen(["git", "archive", "--format=tar", sha, "--", *selected], cwd=ROOT, stdout=subprocess.PIPE)
        try:
            with tarfile.open(fileobj=command.stdout, mode="r|") as archive:
                for member in archive:
                    if not member.isfile() or member.name in overrides:
                        continue
                    destination = out / member.name
                    if not destination.resolve().is_relative_to(out):
                        raise ValueError("Historical archive has an unsafe path")
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    source = archive.extractfile(member)
                    with destination.open("wb") as target:
                        shutil.copyfileobj(source, target)
                    copied += 1
            # Streaming tar readers stop at their end marker; Git can still be
            # writing record padding. Consume it before closing the pipe.
            while command.stdout.read(64 * 1024):
                pass
        finally:
            command.stdout.close()
            returncode = command.wait()
        if returncode != 0:
            raise RuntimeError("Git archive failed")
        origin = {"kind": "git", "commit": sha}
    for key, source in overrides.items():
        copy_file(source, out / key)
        copied += 1
    if args.cache:
        cache = args.cache.resolve(strict=True)
        if (cache / "imported").is_dir():
            shutil.copytree(cache / "imported", out / ".godot/imported")
        for name in ["global_script_class_cache.cfg", "uid_cache.bin", ".gdignore"]:
            if (cache / name).is_file():
                copy_file(cache / name, out / ".godot" / name)
    fingerprints = {}
    for path in candidates(out):
        key = path.relative_to(out).as_posix()
        fingerprints[key] = digest(path)
    stamp = {"schema": 1, "key": args.key, "label": args.label, "origin": origin,
             "frozen_at": datetime.now(timezone.utc).isoformat(), "files": fingerprints,
             "recovered_evidence": evidence, "copied_files": copied,
             "source_fingerprint": hashlib.sha256(json.dumps(fingerprints, sort_keys=True).encode()).hexdigest()}
    (out / "history-source.json").write_text(json.dumps(stamp, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"HISTORY_STAGE_READY key={args.key} files={copied} source={stamp['source_fingerprint']} path={out}")


if __name__ == "__main__":
    main()
