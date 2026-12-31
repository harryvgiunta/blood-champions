"""Capture and edit the 15-second Blood Champions gameplay trailers (1280x720 @ 60fps).

Outputs two beat-synced 15.00s master MP4s from the same live 60fps Godot Movie Maker capture:
  - media/blood-champions-trailer-15s-boss.mp4    (boss_theme.ogg, 40.0s -> 55.0s)
  - media/blood-champions-trailer-15s-guitar.mp4  (combat_03.ogg technical guitar shred, 34.2s -> 49.2s)
"""
import argparse
import os
import re
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / ".runtime" / "trailer_15s"
RAW_AVI = OUT_DIR / "raw.avi"

FONT_TITLE = ROOT / "assets/ui/fonts/PirataOne-Regular.ttf"
FONT_IMPACT = ROOT / "assets/ui/fonts/BarlowCondensed-BlackItalic.ttf"
FONT_SERIF = ROOT / "assets/ui/fonts/IMFellEnglish-Regular.ttf"

W, H, FPS = 1280, 720, 60

# Two beat-locked music profiles (each totals EXACTLY 15.00s!):
PROFILES = {
    "boss": {
        "music": ROOT / "assets/audio/music/boss_theme.ogg",
        "music_start": 40.0,
        "out": ROOT / "media/blood-champions-trailer-15s-boss.mp4",
        "end_dur": 1.50,
        "shots": [
            {"id": "01_briarwood_lich",        "dur": 2.20, "trim_head": 0.15, "headline": "5 DEADLY REALMS",              "sub": "The Briarwood  ·  The Lich"},
            {"id": "02_causeway_captain",      "dur": 2.20, "trim_head": 0.15, "headline": "CRUSHING BOSSES",              "sub": "The Drowned Causeway  ·  Sea Captain"},
            {"id": "03_pale_gorge_sovereign",  "dur": 2.10, "trim_head": 0.12, "headline": "LETHAL ARENAS",                "sub": "The Pale Gorge  ·  Glacier Sovereign"},
            {"id": "04_sanctuary_brimstone",   "dur": 2.10, "trim_head": 0.15, "headline": "WILD BUILDS & SPELLS",         "sub": "Black Sanctuary  ·  Brimstone Ram"},
            {"id": "05_hollow_portals_ambush", "dur": 1.90, "trim_head": 0.20, "headline": "BRANCHING RUNS",               "sub": "Choose Your Realm  ·  Poke The Bear"},
            {"id": "06_loop2_superbosses",     "dur": 3.00, "trim_head": 0.12, "headline": "INFINITE LOOPS · SUPERBOSSES", "sub": "Cross-Biome Chaos  ·  Ascended Titans"},
        ],
    },
    "guitar": {
        # Locked to exact transient peaks of combat_03.ogg:
        # 34.2s (hit) -> 36.4s (hit) -> 38.6s (hit) -> 40.7s (hit) -> 42.8s (sweep-picking riser!)
        # -> 44.7s (EXPLOSIVE FULL-BAND DROP onto Triple Superbosses!) -> 47.2s (hit onto End Card!) -> 49.2s
        "music": ROOT / "assets/audio/music/combat_03.ogg",
        "music_start": 34.20,
        "out": ROOT / "media/blood-champions-trailer-15s-guitar.mp4",
        "end_dur": 2.00,
        "shots": [
            {"id": "01_briarwood_lich",        "dur": 2.20, "trim_head": 0.15, "headline": "5 DEADLY REALMS",              "sub": "The Briarwood  ·  The Lich"},
            {"id": "02_causeway_captain",      "dur": 2.20, "trim_head": 0.15, "headline": "CRUSHING BOSSES",              "sub": "The Drowned Causeway  ·  Sea Captain"},
            {"id": "03_pale_gorge_sovereign",  "dur": 2.10, "trim_head": 0.12, "headline": "LETHAL ARENAS",                "sub": "The Pale Gorge  ·  Glacier Sovereign"},
            {"id": "04_sanctuary_brimstone",   "dur": 2.10, "trim_head": 0.15, "headline": "WILD BUILDS & SPELLS",         "sub": "Black Sanctuary  ·  Brimstone Ram"},
            {"id": "05_hollow_portals_ambush", "dur": 1.90, "trim_head": 0.20, "headline": "BRANCHING RUNS",               "sub": "Choose Your Realm  ·  Poke The Bear"},
            {"id": "06_loop2_superbosses",     "dur": 2.50, "trim_head": 0.12, "headline": "INFINITE LOOPS · SUPERBOSSES", "sub": "Cross-Biome Chaos  ·  Ascended Titans"},
        ],
    },
}


def find_godot() -> str:
    for cand in [
        "Godot_v4.7-stable_win64.exe",
        str(ROOT / ".runtime/godot/Godot_v4.7.2-stable_win64.exe"),
    ]:
        p = Path(cand)
        if p.is_file():
            return str(p)
    return "Godot_v4.7-stable_win64.exe"


def run_capture() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if RAW_AVI.exists():
        RAW_AVI.unlink()
    godot = find_godot()
    cmd = [
        godot,
        "--path", str(ROOT),
        "--windowed",
        "--resolution", f"{W}x{H}",
        "--disable-vsync",
        "--fixed-fps", str(FPS),
        "--write-movie", str(RAW_AVI),
        "--script", "res://tools/trailer_15s.gd",
        "--", "--no-mouse-capture",
    ]
    env = os.environ.copy()
    env["IRONWOOD_MOUSE_CAPTURE"] = "0"
    print("Capturing polished live 60fps 3D trailer footage via Godot Movie Maker...", flush=True)
    log_path = OUT_DIR / "godot_capture.log"
    with log_path.open("wb") as logf:
        proc = subprocess.run(cmd, cwd=ROOT, env=env, stdout=logf, stderr=subprocess.STDOUT, timeout=300)
    log_txt = log_path.read_text(encoding="utf-8", errors="replace")
    if proc.returncode != 0 or "TRAILER_CAPTURE_OK" not in log_txt:
        print(log_txt[-4000:])
        raise SystemExit(f"Godot capture failed (exit={proc.returncode}); see {log_path}")
    print(f"Capture succeeded: {RAW_AVI} ({RAW_AVI.stat().st_size / (1024*1024):.1f} MB)", flush=True)


def detect_non_black_segments(avi_path: Path) -> list[tuple[float, float]]:
    dur_out = subprocess.check_output(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration",
         "-of", "default=noprint_wrappers=1:nokey=1", str(avi_path)],
        text=True,
    ).strip()
    total_dur = float(dur_out)
    proc = subprocess.run(
        ["ffmpeg", "-i", str(avi_path), "-vf", "blackdetect=d=0.10:pix_th=0.05", "-an", "-f", "null", "-"],
        capture_output=True, text=True,
    )
    blacks = []
    for m in re.finditer(r"black_start:([0-9.]+)\s+black_end:([0-9.]+)", proc.stderr):
        blacks.append((float(m.group(1)), float(m.group(2))))
    segs = []
    cursor = 0.0
    for bs, be in blacks:
        if bs - cursor >= 1.2:
            segs.append((cursor + 0.05, bs - 0.04))
        cursor = be
    if total_dur - cursor >= 1.2:
        segs.append((cursor + 0.05, total_dur - 0.04))
    print(f"Detected {len(segs)} shot segments (total AVI={total_dur:.2f}s):", flush=True)
    for idx, (s, e) in enumerate(segs):
        print(f"  Seg {idx+1}: {s:.3f}s -> {e:.3f}s ({e-s:.2f}s)", flush=True)
    return segs


def make_callout_overlay(path: Path, headline: str, sub: str, accent: tuple[int, int, int]) -> None:
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    grad = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(grad)
    for y in range(H - 180, H):
        alpha = int(175 * ((y - (H - 180)) / 180.0) ** 1.55)
        gdraw.line([(0, y), (W, y)], fill=(8, 6, 8, alpha))
    img = Image.alpha_composite(img, grad)
    draw = ImageDraw.Draw(img)

    f_head = ImageFont.truetype(str(FONT_IMPACT), 46)
    f_sub = ImageFont.truetype(str(FONT_SERIF), 23)

    x0, y0 = 58, H - 118
    draw.rectangle([x0 - 16, y0 + 6, x0 - 9, y0 + 78], fill=(*accent, 245))

    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(shadow)
    sdraw.text((x0 + 3, y0 + 3), headline, font=f_head, fill=(0, 0, 0, 235))
    sdraw.text((x0 + 2, y0 + 54), sub, font=f_sub, fill=(0, 0, 0, 225))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=4))
    img = Image.alpha_composite(img, shadow)

    draw = ImageDraw.Draw(img)
    draw.text((x0, y0), headline, font=f_head, fill=(250, 238, 214, 255))
    draw.text((x0 + 1, y0 + 52), sub, font=f_sub, fill=(218, 188, 130, 248))
    img.save(path)


def make_end_card(path: Path) -> None:
    img = Image.new("RGB", (W, H), (14, 12, 16))
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(glow)
    cx, cy = W // 2, H // 2 - 22
    for r in range(440, 0, -6):
        t = 1.0 - (r / 440.0)
        red = int(142 * (t ** 2.1))
        grn = int(22 * (t ** 2.6))
        blu = int(16 * (t ** 2.6))
        a = int(205 * (t ** 1.85))
        gdraw.ellipse([cx - r * 1.38, cy - r * 0.88, cx + r * 1.38, cy + r * 0.88], fill=(red, grn, blu, a))
    img = Image.alpha_composite(img.convert("RGBA"), glow).convert("RGB")
    draw = ImageDraw.Draw(img)

    m = 34
    draw.rectangle([m, m, W - m, H - m], outline=(126, 98, 62), width=2)
    draw.rectangle([m + 7, m + 7, W - m - 7, H - m - 7], outline=(68, 50, 36), width=1)

    dy = cy - 155
    draw.polygon([(cx, dy - 26), (cx + 18, dy), (cx, dy + 26), (cx - 18, dy)], fill=(196, 26, 24), outline=(238, 198, 118))
    draw.polygon([(cx, dy - 13), (cx + 8, dy), (cx, dy + 13), (cx - 8, dy)], fill=(252, 86, 48))

    f_blood = ImageFont.truetype(str(FONT_SERIF), 44)
    f_champ = ImageFont.truetype(str(FONT_TITLE), 136)
    f_tag = ImageFont.truetype(str(FONT_IMPACT), 32)
    f_foot = ImageFont.truetype(str(FONT_SERIF), 22)

    t1 = "B L O O D"
    t2 = "Champions"
    t3 = "5 REALMS   ·   BRANCHING RUNS   ·   INFINITE LOOPS"
    t4 = "Solo & Co-op Action Roguelite"

    # Subtle crimson aura behind "Champions" + crisp dark drop shadow
    aura = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ad = ImageDraw.Draw(aura)
    bb2 = ad.textbbox((0, 0), t2, font=f_champ)
    tw2 = bb2[2] - bb2[0]
    ad.text((cx - tw2 // 2, cy - 70), t2, font=f_champ, fill=(210, 38, 24, 150))
    aura = aura.filter(ImageFilter.GaussianBlur(radius=10))
    img = Image.alpha_composite(img.convert("RGBA"), aura).convert("RGB")

    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    for txt, fnt, yy in [(t1, f_blood, cy - 112), (t2, f_champ, cy - 70), (t3, f_tag, cy + 106), (t4, f_foot, cy + 158)]:
        bb = sd.textbbox((0, 0), txt, font=fnt)
        tw = bb[2] - bb[0]
        sd.text((cx - tw // 2 + 4, yy + 5), txt, font=fnt, fill=(0, 0, 0, 248))
    sh = sh.filter(ImageFilter.GaussianBlur(radius=6))
    img = Image.alpha_composite(img.convert("RGBA"), sh).convert("RGB")
    draw = ImageDraw.Draw(img)

    draw.line([(cx - 350, cy + 92), (cx + 350, cy + 92)], fill=(176, 136, 76), width=2)

    for txt, fnt, yy, col in [
        (t1, f_blood, cy - 112, (236, 68, 44)),
        (t2, f_champ, cy - 70,  (252, 240, 210)),
        (t3, f_tag,   cy + 106, (238, 198, 118)),
        (t4, f_foot,  cy + 158, (186, 174, 154)),
    ]:
        bb = draw.textbbox((0, 0), txt, font=fnt)
        tw = bb[2] - bb[0]
        draw.text((cx - tw // 2, yy), txt, font=fnt, fill=col)

    img.save(path)


def assemble_profile(name: str, segs: list[tuple[float, float]]) -> None:
    prof = PROFILES[name]
    shot_plan = prof["shots"]
    if len(segs) < len(shot_plan):
        raise SystemExit(f"Expected {len(shot_plan)} shots in raw AVI, found {len(segs)}")

    accents = [
        (232, 86, 36),   # Briarwood ember
        (42, 212, 196),  # Causeway seafoam
        (110, 214, 255), # Pale Gorge frost
        (255, 92, 28),   # Black Sanctuary magma
        (246, 198, 52),  # Gilded Ambush gold
        (225, 42, 255),  # Superboss violet-crimson
    ]

    clips_dir = OUT_DIR / f"clips_{name}"
    clips_dir.mkdir(parents=True, exist_ok=True)
    clip_paths = []

    for idx, (plan, (seg_s, seg_e)) in enumerate(zip(shot_plan, segs)):
        ov_path = clips_dir / f"ov_{idx:02d}.png"
        make_callout_overlay(ov_path, plan["headline"], plan["sub"], accents[idx])

        dur = plan["dur"]
        start = min(seg_s + plan["trim_head"], max(seg_s, seg_e - dur - 0.04))
        if start + dur > seg_e:
            start = max(seg_s, seg_e - dur)
        clip_out = clips_dir / f"shot_{idx:02d}.mp4"

        if idx == 0:
            fade_in_fx = ",fade=t=in:st=0:d=0.16"
        elif idx == 5:
            fade_in_fx = ",fade=t=in:st=0:d=0.10:color=white"
        else:
            fade_in_fx = ",fade=t=in:st=0:d=0.05:color=black"

        ov_fade_out = max(0.2, dur - 0.22)
        fc = (
            f"[0:v]trim=start={start:.3f}:duration={dur:.3f},setpts=PTS-STARTPTS,"
            f"eq=contrast=1.06:saturation=1.13:brightness=0.01,"
            f"vignette=PI/5.2{fade_in_fx}[base];"
            f"[1:v]format=rgba,fade=t=in:st=0.08:d=0.15:alpha=1,"
            f"fade=t=out:st={ov_fade_out:.3f}:d=0.18:alpha=1[ov];"
            f"[base][ov]overlay=0:0:shortest=1[v];"
            f"[0:a]atrim=start={start:.3f}:duration={dur:.3f},asetpts=PTS-STARTPTS,"
            f"afade=t=in:st=0:d=0.04,afade=t=out:st={dur-0.06:.3f}:d=0.06[a]"
        )
        subprocess.run(
            [
                "ffmpeg", "-y", "-v", "error",
                "-i", str(RAW_AVI),
                "-loop", "1", "-t", f"{dur:.3f}", "-i", str(ov_path),
                "-filter_complex", fc,
                "-map", "[v]", "-map", "[a]",
                "-r", str(FPS), "-c:v", "libx264", "-preset", "medium", "-crf", "18",
                "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2",
                str(clip_out),
            ],
            check=True,
        )
        clip_paths.append(clip_out)

    end_png = clips_dir / "end_card.png"
    make_end_card(end_png)
    end_mp4 = clips_dir / "shot_06_endcard.mp4"
    end_dur = float(prof["end_dur"])
    end_frames = int(round(end_dur * FPS))
    subprocess.run(
        [
            "ffmpeg", "-y", "-v", "error",
            "-loop", "1", "-i", str(end_png),
            "-f", "lavfi", "-t", f"{end_dur:.3f}", "-i", "anullsrc=r=48000:cl=stereo",
            "-filter_complex",
            f"[0:v]scale=2560:1440,zoompan=z='min(1.06,1.0+0.0005*on)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d={end_frames}:s={W}x{H}:fps={FPS},"
            f"fade=t=in:st=0:d=0.14:color=white,fade=t=out:st={end_dur-0.30:.3f}:d=0.30:color=black[v]",
            "-map", "[v]", "-map", "1:a",
            "-t", f"{end_dur:.3f}", "-r", str(FPS),
            "-c:v", "libx264", "-preset", "medium", "-crf", "16", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2",
            str(end_mp4),
        ],
        check=True,
    )
    clip_paths.append(end_mp4)

    concat_txt = clips_dir / "concat.txt"
    concat_txt.write_text("\n".join(f"file '{p.as_posix()}'" for p in clip_paths), encoding="utf-8")
    merged_mp4 = clips_dir / "merged.mp4"
    subprocess.run(
        [
            "ffmpeg", "-y", "-v", "error",
            "-f", "concat", "-safe", "0", "-i", str(concat_txt),
            "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2",
            str(merged_mp4),
        ],
        check=True,
    )

    out_mp4: Path = prof["out"]
    out_mp4.parent.mkdir(parents=True, exist_ok=True)
    music_track: Path = prof["music"]
    music_start = float(prof["music_start"])
    subprocess.run(
        [
            "ffmpeg", "-y", "-v", "error",
            "-i", str(merged_mp4),
            "-ss", f"{music_start:.2f}", "-t", "15.0", "-i", str(music_track),
            "-filter_complex",
            "[0:a]volume=0.78,acompressor=threshold=-16dB:ratio=3:attack=5:release=60[sfx];"
            "[1:a]volume=0.92,afade=t=in:st=0:d=0.14,afade=t=out:st=14.40:d=0.60[mus];"
            "[sfx][mus]amix=inputs=2:duration=first:dropout_transition=0:normalize=0,"
            "alimiter=limit=0.95[aout]",
            "-map", "0:v", "-map", "[aout]",
            "-t", "15.0",
            "-c:v", "copy",
            "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2",
            "-movflags", "+faststart",
            str(out_mp4),
        ],
        check=True,
    )
    size_mb = out_mp4.stat().st_size / (1024 * 1024)
    print(f"TRAILER_READY [{name}] {out_mp4} ({size_mb:.2f} MB)", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--edit-only", action="store_true", help="Skip Godot capture and re-edit existing raw.avi")
    ap.add_argument("--profiles", default="boss,guitar", help="Comma-separated profiles to render (boss,guitar)")
    args = ap.parse_args()
    if not args.edit_only:
        run_capture()
    segs = detect_non_black_segments(RAW_AVI)
    for prof_name in [p.strip() for p in args.profiles.split(",") if p.strip()]:
        assemble_profile(prof_name, segs)


if __name__ == "__main__":
    main()
