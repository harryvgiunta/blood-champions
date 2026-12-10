import json, subprocess
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
HERE = Path(r"C:\tmp\ironwood\blood_champions") / ".runtime/attack-history-review/ability-montage/work"; HERE.mkdir(parents=True, exist_ok=True)
ROOT = Path(r"C:\tmp\ironwood\blood_champions")
CL = ROOT / ".runtime/attack-history-review/ability-montage/clips"
plan = json.load(open(HERE / "plan.json", encoding="utf-8"))
rows = []
for a in plan:
    for i, v in enumerate(a["versions"]):
        rows.append((f"{a['id']}-v{i+1}", v))
font = ImageFont.truetype(r"C:\Windows\Fonts\arial.ttf", 16)
TW, TH, N, PER = 288, 180, 5, 24
for sheet in range(0, len(rows), PER):
    chunk = rows[sheet:sheet + PER]
    img = Image.new("RGB", (220 + TW * N, TH * len(chunk)), (0, 0, 0))
    pen = ImageDraw.Draw(img)
    for r, (tag, v) in enumerate(chunk):
        clip = CL / f"{tag}.mp4"
        dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(clip)], capture_output=True, text=True).stdout)
        for k in range(N):
            t = dur * (k + 0.5) / N
            raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{t:.3f}", "-i", str(clip), "-vf", f"crop=1440:900:0:96,scale={TW}:{TH}", "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True).stdout
            if len(raw) == TW * TH * 3:
                img.paste(Image.frombytes("RGB", (TW, TH), raw), (220 + k * TW, r * TH))
        pen.text((6, r * TH + 6), tag, font=font, fill=(255, 220, 120))
        pen.text((6, r * TH + 28), (v.get("name") or "")[:24], font=font, fill=(230, 230, 230))
        pen.text((6, r * TH + 50), (v.get("animation") or "-")[:26], font=font, fill=(170, 170, 170))
        pen.text((6, r * TH + 72), (v.get("commit") or v.get("build") or "")[:12], font=font, fill=(170, 170, 170))
        pen.text((6, r * TH + 94), f"{dur:.1f}s", font=font, fill=(170, 170, 170))
    out = HERE / f"verify_{sheet // PER + 1}.jpg"
    img.save(out, quality=82); print(out)
