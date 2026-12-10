"""Recover completed, source-labelled takes from an interrupted Godot AVI.

Only takes whose full sample list was printed by the real driver are retained.
The unfinished trailing take is never invented. The original movie/log remain
untouched; FFmpeg rebuilds container indexes without re-encoding pictures.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    args = parser.parse_args()
    folder = args.folder.resolve(strict=True)
    manifest_path = folder / "manifest.json"
    if manifest_path.exists():
        raise ValueError("A manifest already exists; refusing to replace its provenance")
    source = folder / "rehearsal.avi"
    recovered = folder / "recovered.avi"
    log_path = folder / "godot.log"
    text = log_path.read_text(encoding="utf-8", errors="strict")
    matches = re.findall(r"(?m)^REHEARSAL_TAKE (\w+) (\w+) (\[.*\])$", text)
    if not matches:
        raise ValueError("No completed take receipts in the original driver log")
    command = ["ffmpeg", "-hide_banner", "-v", "warning", "-nostdin", "-y", "-fflags", "+discardcorrupt",
               "-i", str(source), "-map", "0:v:0", "-c:v", "copy", "-an", str(recovered)]
    result = subprocess.run(command, capture_output=True, text=True, timeout=60)
    (folder / "recovery.log").write_text(result.stdout + result.stderr, encoding="utf-8")
    if result.returncode:
        raise RuntimeError("Container recovery failed; inspect recovery.log")
    data = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
                                              "-show_entries", "stream=nb_frames,r_frame_rate", "-of", "json", str(recovered)], text=True))
    stream = data["streams"][0]
    frames = int(stream["nb_frames"])
    if stream["r_frame_rate"] != "60/1":
        raise ValueError("Recovery requires the driver's documented 60 FPS")
    takes = []
    for key, view, sample_text in matches:
        samples = json.loads(sample_text)
        origins = {sample["draw"] - sample["physics_tick"] for sample in samples}
        if len(origins) != 1:
            raise ValueError(f"{key}: inconsistent frame-clock receipts")
        press = origins.pop()
        end = max(sample["draw"] for sample in samples)
        if end >= frames:
            raise ValueError(f"{key}: completed take exceeds surviving movie frames")
        if not any(sample["beat"] == "after" for sample in samples):
            raise ValueError(f"{key}: no completed decay/recovery sample")
        takes.append({"id": key, "view": view, "start_draw": max(0, press - 18), "press_draw": press,
                      "end_draw": end, "samples": samples, "events": [],
                      "capture_mode": "recovered_performed_gameplay", "requires_frame_calibration": True})
    manifest = {"schema": 1, "fps": 60, "media_path": "recovered.avi", "movie_frames": frames,
                "requires_frame_calibration": True, "takes": takes,
                "recovery": {"original_movie": "rehearsal.avi", "log": "godot.log",
                             "log_sha256": hashlib.sha256(log_path.read_bytes()).hexdigest(),
                             "mode": "MJPEG picture stream copied; completed driver receipts only",
                             "unfinished_trailing_take_included": False}}
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"HISTORY_RECOVERY_DONE takes={len(takes)} frames={frames} movie={recovered}")


if __name__ == "__main__":
    main()
