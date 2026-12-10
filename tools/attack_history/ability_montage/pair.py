"""Side-by-side: for each ability pair, frames at 30/45/60/75% from both versions, stacked."""
import sys, subprocess
from pathlib import Path
CL = Path(r"C:\tmp\ironwood\blood_champions\.runtime\attack-history-review\ability-montage\clips")
out = sys.argv[1]; specs = sys.argv[2:]  # ability:a:b
from PIL import Image, ImageDraw, ImageFont
font = ImageFont.truetype(r"C:\Windows\Fonts\arial.ttf", 18)
TW, TH = 400, 250; P = [0.2, 0.35, 0.5, 0.65]
rows = []
for s in specs:
    aid, a, b = s.split(":")
    for v in (a, b):
        clip = CL / f"{aid}-v{v}.mp4"
        dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(clip)], capture_output=True, text=True).stdout)
        row = Image.new("RGB", (TW * len(P), TH))
        for k, f in enumerate(P):
            raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{dur*f:.3f}", "-i", str(clip), "-vf", f"crop=720:450:360:396,scale={TW}:{TH}", "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True).stdout
            row.paste(Image.frombytes("RGB", (TW, TH), raw), (k * TW, 0))
        ImageDraw.Draw(row).text((6, 6), f"{aid} v{v}", font=font, fill=(255, 230, 0))
        rows.append(row)
img = Image.new("RGB", (TW * len(P), TH * len(rows)))
for i, r in enumerate(rows): img.paste(r, (0, i * TH))
img.save(out, quality=85); print(out)
