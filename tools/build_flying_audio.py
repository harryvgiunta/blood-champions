"""Build original flying-creature one-shots using the shared Forge synthesis/master.

    python tools/build_flying_audio.py

Requires NumPy, SciPy and FFmpeg, like tools/forge_combat_foley.py. No samples.
"""
from __future__ import annotations

import hashlib
import json
import tempfile
from pathlib import Path

from forge_combat_foley import Bed, encode_and_measure, master

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/audio/sfx/flying"


def screech(bed: Bed, take: int) -> None:
    length = (0.20, 0.23, 0.18)[take]
    bed.throat(0.0, length, (1430, 1210, 1640)[take], (510, 470, 640)[take],
               ((1780, .65, 2.7), (2850, .8, 3.2), (4360, .28, 4.5)), .42, apex=.12)
    bed.rub(.008, length * .82, (6100, 3400, 1900), .16, apex=.16, width=1.35, rough=73)
    bed.grain(0.0, .009, 2300, 6200, .16)


def grimoire(bed: Bed, take: int) -> None:
    bed.rub(0.0, (.16, .19, .14)[take], (850, 3800, 1700), .21, apex=.35, rough=53)
    bed.grit(.025, .11, 9 + take * 2, (1200, 6200), .008, .18)
    bed.hit(.04, "iron", (980, 830, 1170)[take], .025, .13)
    bed.throat(.055, .28, 180 + take * 21, 78 + take * 13,
               ((460, .7, 3), (1080, .55, 5), (2190, .25, 5)), .20)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = {"source": "tools/build_flying_audio.py", "license": "CC BY-NC-SA 4.0",
                "inputs": "Original seeded synthesis; no recordings or external samples.",
                "format": "48000 Hz mono Ogg Vorbis q6", "cues": []}
    with tempfile.TemporaryDirectory(prefix="flying-audio-") as folder:
        stage = Path(folder)
        for stem, recipe in (("screech", screech), ("grimoire", grimoire)):
            for take in range(3):
                key = f"{stem}_{take + 1:02d}"
                seed = int.from_bytes(hashlib.sha256(f"flying-v1/{key}".encode()).digest()[:8], "little")
                bed = Bed(seed)
                recipe(bed, take)
                path = stage / (key + ".ogg")
                _, metrics = encode_and_measure(path, master(bed.x, -8.0))
                manifest["cues"].append({"file": path.name, "seed_hex": f"{seed:016x}", **metrics})
        for cue in manifest["cues"]:
            (stage / cue["file"]).replace(OUT / cue["file"])
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Built {len(manifest['cues'])} measured flying creature cues in {OUT}")


if __name__ == "__main__":
    main()
