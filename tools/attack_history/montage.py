"""Build source-labelled historical attack montages from an explicit frame plan.

This edits recorded footage only. It never changes or starts the game.
Input: schema-1 JSON with catalog, versions, gaps. Every version has id,
attack_id, catalog_key, name, side, category, version_label, source and a
recording {kind, path, fps, start_frame, end_frame_exclusive}. Image sequences
use a printf path and the same frame interval. Source intervals are never
inferred from a filename or padded with fabricated motion.
"""
from __future__ import annotations

import argparse
import concurrent.futures
from fractions import Fraction
import hashlib
import json
from pathlib import Path
import re
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
FPS = 60
WIDTH, HEIGHT, TOP = 1280, 800, 96
PICTURE_HEIGHT = HEIGHT - TOP
ID_PATTERN = re.compile(r"A\d{3,}-V\d{2,}")


def run(args: list[str], *, cwd: Path | None = None) -> str:
    result = subprocess.run(args, cwd=cwd, capture_output=True, text=True,
                            encoding="utf-8", errors="replace", timeout=180)
    if result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}): {args[0]}\n{result.stderr}")
    return result.stdout


def probe(path: Path) -> dict:
    return json.loads(run(["ffprobe", "-v", "error", "-show_streams", "-show_format",
                           "-show_chapters", "-of", "json", str(path)]))


def fingerprint(value: object) -> str:
    return hashlib.sha256(json.dumps(value, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


def relative(path: Path, root: Path) -> str:
    return path.relative_to(root).as_posix()


def validate_plan(plan: dict) -> None:
    if plan.get("schema") != 1 or not plan.get("catalog") or not plan.get("versions"):
        raise ValueError("Expected schema 1, a complete catalog and recorded versions")
    catalog = {row["key"]: row for row in plan["catalog"]}
    if len(catalog) != len(plan["catalog"]):
        raise ValueError("Duplicate catalog key")
    ids = set()
    for row in plan["versions"]:
        key = row["id"]
        if not ID_PATTERN.fullmatch(key) or key in ids:
            raise ValueError(f"Invalid or duplicate version label: {key}")
        ids.add(key)
        if row["catalog_key"] not in catalog or not key.startswith(row["attack_id"] + "-"):
            raise ValueError(f"Unmatched catalog/version label: {key}")
        record = row["recording"]
        if record["kind"] not in ("video", "sequence"):
            raise ValueError(f"{key}: unsupported recording kind")
        start, end = record["start_frame"], record["end_frame_exclusive"]
        if not isinstance(start, int) or not isinstance(end, int) or not 0 <= start < end:
            raise ValueError(f"{key}: invalid source frame interval")
        if Fraction(str(record["fps"])) <= 0:
            raise ValueError(f"{key}: invalid source frame rate")
        if not row.get("source") or not row.get("version_label"):
            raise ValueError(f"{key}: missing historical provenance")


def label_plate(row: dict, path: Path) -> None:
    from PIL import Image, ImageDraw, ImageFont
    fonts = ROOT / "assets/ui/fonts"
    regular = fonts / "IMFellEnglish-Regular.ttf"
    plate = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    pen = ImageDraw.Draw(plate)
    pen.rectangle((0, 0, WIDTH, TOP - 1), fill=(17, 21, 25, 255))
    title = f"{row['id']}   {row['name']}"
    size = 34
    while size > 21:
        font = ImageFont.truetype(str(regular), size)
        if pen.textlength(title, font=font) < WIDTH - 40:
            break
        size -= 1
    pen.text((20, 8), title, font=font, fill=(246, 238, 219, 255))
    subtitle = f"{row['side'].upper()} {row['category'].upper()}  |  {row['version_label']}"
    small = ImageFont.truetype(str(regular), 21)
    while pen.textlength(subtitle, font=small) > WIDTH - 40:
        subtitle = subtitle[:-2]
    pen.text((20, 54), subtitle, font=small, fill=(221, 186, 117, 255))
    plate.save(path)


def source_path(record: dict) -> Path:
    path = Path(record["path"])
    return path if path.is_absolute() else ROOT / path


def frame_count(row: dict) -> int:
    record = row["recording"]
    duration = Fraction(record["end_frame_exclusive"] - record["start_frame"], 1) / Fraction(str(record["fps"]))
    return round(duration * FPS)


def validate_clip(path: Path, expected_frames: int, label: str) -> dict:
    info = probe(path)
    video = next(stream for stream in info["streams"] if stream["codec_type"] == "video")
    actual_frames = int(video["nb_frames"])
    if (video["codec_name"] != "h264" or video["width"] != WIDTH or video["height"] != HEIGHT
            or video["pix_fmt"] != "yuv420p" or Fraction(video["r_frame_rate"]) != FPS
            or actual_frames != expected_frames):
        raise ValueError(f"{label}: encoded media does not match its frame plan: {video}")
    stored = json.loads(info["format"].get("tags", {}).get("comment", "{}"))
    if stored.get("id") != label:
        raise ValueError(f"{label}: encoded identity does not match manifest")
    return info


def encode(row: dict, out: Path, overwrite: bool) -> dict:
    target = out / "clips" / f"{row['id']}.mp4"
    label = out / "labels" / f"{row['id']}.png"
    stamp = out / "clips" / f"{row['id']}.json"
    record = row["recording"]
    path = source_path(record)
    frames = frame_count(row)
    recipe = fingerprint({"row": row, "fps": FPS, "size": [WIDTH, HEIGHT], "recipe": 1})
    if target.exists() and stamp.exists() and not overwrite:
        saved = json.loads(stamp.read_text(encoding="utf-8"))
        if saved.get("recipe") == recipe:
            validate_clip(target, frames, row["id"])
            return saved
    label_plate(row, label)
    rate = Fraction(str(record["fps"]))
    start = record["start_frame"]
    count = record["end_frame_exclusive"] - start
    duration = Fraction(count, 1) / rate
    args = ["ffmpeg", "-hide_banner", "-v", "error", "-nostdin", "-y"]
    if record["kind"] == "video":
        if not path.is_file():
            raise FileNotFoundError(path)
        video = next(s for s in probe(path)["streams"] if s["codec_type"] == "video")
        if "nb_frames" in video and record["end_frame_exclusive"] > int(video["nb_frames"]):
            raise ValueError(f"{row['id']}: selected interval exceeds its source movie")
        args += ["-ss", f"{float(Fraction(start, 1) / rate):.9f}", "-i", str(path)]
    else:
        for n in range(start, start + count):
            if not Path(str(path) % n).is_file():
                raise FileNotFoundError(f"{row['id']}: missing recorded sequence frame {n}")
        args += ["-framerate", str(rate), "-start_number", str(start), "-i", str(path)]
    args += ["-loop", "1", "-i", str(label)]
    crop = record.get("crop")
    prefix = f"crop={crop[2]}:{crop[3]}:{crop[0]}:{crop[1]}," if crop else ""
    filters = (
        f"[0:v]{prefix}trim=duration={float(duration):.9f},setpts=PTS-STARTPTS,fps={FPS},"
        f"scale={WIDTH}:{PICTURE_HEIGHT}:force_original_aspect_ratio=decrease:flags=lanczos:out_range=tv,"
        f"pad={WIDTH}:{HEIGHT}:(ow-iw)/2:{TOP}:color=black,setsar=1[body];"
        "[body][1:v]overlay=0:0:shortest=1,format=yuv420p[shown]"
    )
    metadata = {"id": row["id"], "catalog_key": row["catalog_key"], "recipe": recipe,
                "source": row["source"], "recording": record}
    args += ["-filter_complex", filters, "-map", "[shown]", "-an", "-frames:v", str(frames),
             "-c:v", "libx264", "-preset", "fast", "-crf", "20", "-threads", "2",
             "-color_range", "tv",
             "-video_track_timescale", "60000", "-movflags", "+faststart",
             "-metadata", "comment=" + json.dumps(metadata, ensure_ascii=False, separators=(",", ":")), str(target)]
    run(args)
    validate_clip(target, frames, row["id"])
    result = {"id": row["id"], "recipe": recipe, "file": relative(target, out), "frames": frames,
              "duration_seconds": frames / FPS, "label": relative(label, out)}
    stamp.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    return result


def split_volumes(versions: list[dict], seconds: float) -> list[list[dict]]:
    groups = []
    for row in versions:
        if not groups or groups[-1][0]["attack_id"] != row["attack_id"]:
            groups.append([])
        groups[-1].append(row)
    volumes: list[list[dict]] = []
    duration = 0.0
    category = None
    for group in groups:
        kind = (group[0]["side"], group[0]["category"])
        length = sum(frame_count(row) for row in group) / FPS
        if not volumes or category != kind or (duration + length > seconds and volumes[-1]):
            volumes.append([])
            duration = 0.0
            category = kind
        volumes[-1].extend(group)
        duration += length
    return volumes


def assemble(rows: list[dict], number: int, out: Path, encoded: dict) -> dict:
    stem = f"volume-{number:02d}"
    playlist = ["ffconcat version 1.0"]
    metadata = [";FFMETADATA1", f"title=Historical attacks | volume {number:02d}"]
    chapters = []
    cursor = 0
    for row in rows:
        clip = encoded[row["id"]]
        frames = clip["frames"]
        playlist += [f"file '{clip['file']}'", f"duration {frames / FPS:.9f}"]
        title = f"{row['id']} | {row['name']} | {row['version_label']}"
        safe_title = title.replace("\\", "\\\\").replace("=", "\\=").replace(";", "\\;").replace("#", "\\#").replace("\n", " ")
        metadata += ["[CHAPTER]", "TIMEBASE=1/60", f"START={cursor}", f"END={cursor+frames}", f"title={safe_title}"]
        chapters.append({"id": row["id"], "start_frame": cursor, "end_frame_exclusive": cursor + frames,
                         "start_seconds": cursor / FPS, "title": title})
        cursor += frames
    (out / f"{stem}.ffconcat").write_text("\n".join(playlist) + "\n", encoding="utf-8")
    (out / f"{stem}.ffmeta").write_text("\n".join(metadata) + "\n", encoding="utf-8")
    run(["ffmpeg", "-hide_banner", "-v", "error", "-nostdin", "-y", "-f", "concat", "-safe", "1",
         "-i", f"{stem}.ffconcat", "-f", "ffmetadata", "-i", f"{stem}.ffmeta", "-map", "0:v:0",
         "-map_metadata", "1", "-map_chapters", "1", "-c:v", "copy", "-an", "-video_track_timescale", "60000",
         "-movflags", "+faststart", f"{stem}.mp4"], cwd=out)
    info = probe(out / f"{stem}.mp4")
    video = next(s for s in info["streams"] if s["codec_type"] == "video")
    if int(video["nb_frames"]) != cursor or len(info["chapters"]) != len(chapters):
        raise ValueError(f"{stem}: footage/manifest chapter count mismatch")
    for actual, expected in zip(info["chapters"], chapters):
        start = Fraction(int(actual["start"])) * Fraction(actual["time_base"])
        end = Fraction(int(actual["end"])) * Fraction(actual["time_base"])
        if (actual["tags"]["title"] != expected["title"]
                or abs(start - Fraction(expected["start_frame"], FPS)) > Fraction(1, 1000)
                or abs(end - Fraction(expected["end_frame_exclusive"], FPS)) > Fraction(1, 1000)):
            raise ValueError(f"{stem}: {expected['id']} chapter label/time mismatch")
    return {"number": number, "file": f"{stem}.mp4", "frames": cursor,
            "duration_seconds": cursor / FPS, "chapters": chapters}


def clock(seconds: float) -> str:
    whole = int(seconds)
    return f"{whole // 60:02d}:{whole % 60:02d}"


def publish_manifest(plan: dict, volumes: list[dict], out: Path, encoded: dict) -> None:
    positions = {chapter["id"]: (volume["file"], chapter) for volume in volumes for chapter in volume["chapters"]}
    versions = []
    for item in plan["versions"]:
        row = dict(item)
        volume, chapter = positions[row["id"]]
        row.update(clip=encoded[row["id"]]["file"], montage=volume,
                   montage_start_frame=chapter["start_frame"], montage_start_seconds=chapter["start_seconds"])
        versions.append(row)
    manifest = dict(plan, versions=versions, volumes=volumes, fps=FPS,
                    audio="Omitted from comparison reels; original recordings are retained.")
    (out / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    lines = ["# Historical attack selection manifest", "", "Choose versions by their on-screen IDs, for example `A001-V02`. No effects have been replaced by this review.", "",
             "Each version retains its source and exact recording interval in [manifest.json](manifest.json). Reels are silent visual comparisons; source audio remains in the original recordings.", "", "## Videos", ""]
    for volume in volumes:
        lines.append(f"- [Volume {volume['number']:02d}]({volume['file']}) — {clock(volume['duration_seconds'])}, {len(volume['chapters'])} labelled versions")
    lines += ["", "## Attack catalog", "", "| Attack | Name | Owners | Recorded versions |", "| --- | --- | --- | --- |"]
    for row in plan["catalog"]:
        owned = [v for v in versions if v["catalog_key"] == row["key"]]
        owners = ", ".join(row.get("owners", []))
        coverage = str(len(owned))
        if row.get("resolved_visuals"):
            coverage = "Shared artwork: " + ", ".join(row["resolved_visuals"])
        elif not row.get("recording_required", True):
            coverage = "No implemented visual to film"
        lines.append(f"| {row['attack_id']} | {row['name']} | {owners} | {coverage} |")
    lines += ["", "## Version index", "", "| Version | Attack | Historical version | Video / time | Source |", "| --- | --- | --- | --- | --- |"]
    for row in versions:
        volume, chapter = positions[row["id"]]
        source = row["source"].get("label", row["source"].get("key", "Recorded source"))
        text = row["version_label"].replace("|", "/")
        lines.append(f"| [{row['id']}]({row['clip']}) | {row['name']} | {text} | [{volume} {clock(chapter['start_seconds'])}]({volume}#t={chapter['start_seconds']:.3f}) | {source} |")
    if plan.get("gaps"):
        lines += ["", "## Explicit coverage gaps", "", "These are not represented by invented footage or approximate reconstructions.", ""]
        for gap in plan["gaps"]:
            lines.append("- " + (gap if isinstance(gap, str) else json.dumps(gap, ensure_ascii=False)))
    (out / "manifest.md").write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--plan", required=True, type=Path)
    parser.add_argument("--out", type=Path, default=ROOT / ".runtime/attack-history-review/review")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--volume-seconds", type=float, default=300.0)
    parser.add_argument("--overwrite", action="store_true")
    parser.add_argument("--only", default="", help="Explicit version IDs for a small pipeline check; writes a separate output plan")
    args = parser.parse_args()
    plan = json.loads(args.plan.read_text(encoding="utf-8"))
    validate_plan(plan)
    if args.only:
        picked = set(args.only.split(","))
        plan["versions"] = [row for row in plan["versions"] if row["id"] in picked]
        if {row["id"] for row in plan["versions"]} != picked:
            raise ValueError("Unknown requested version ID")
        plan["partial_pipeline_check"] = True
    out = args.out.resolve()
    for sub in ("clips", "labels"):
        (out / sub).mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    encoded = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        futures = {pool.submit(encode, row, out, args.overwrite): row for row in plan["versions"]}
        for future in concurrent.futures.as_completed(futures):
            result = future.result()
            encoded[result["id"]] = result
            print(f"MONTAGE_PROGRESS {len(encoded)}/{len(futures)} {result['id']}", flush=True)
    volumes = [assemble(rows, n, out, encoded) for n, rows in enumerate(split_volumes(plan["versions"], args.volume_seconds), 1)]
    publish_manifest(plan, volumes, out, encoded)
    print(f"MONTAGE_DONE versions={len(encoded)} volumes={len(volumes)} seconds={time.monotonic()-started:.1f} manifest={out / 'manifest.md'}", flush=True)


if __name__ == "__main__":
    main()
