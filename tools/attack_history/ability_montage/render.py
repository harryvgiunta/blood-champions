"""Render the ability-history montage from plan.json.

Layout (1920x1080): header bar with ability name + version counter, gameplay at 1440x900,
sidebar with date/source/animation/description/stats, timeline strip of the ability's history.
"""
import json, subprocess, textwrap, datetime, sys, os, shutil
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

HERE = Path(r"C:\tmp\ironwood\blood_champions") / ".runtime/attack-history-review/ability-montage/work"; HERE.mkdir(parents=True, exist_ok=True)
ROOT = Path(r"C:\tmp\ironwood\blood_champions")
OUT = ROOT / ".runtime/attack-history-review/ability-montage"
CLIPS = OUT / "clips"; PANELS = OUT / "panels"
for d in (CLIPS, PANELS): d.mkdir(parents=True, exist_ok=True)
FONTS = ROOT / "assets/ui/fonts"
F_HEAD = lambda s: ImageFont.truetype(str(FONTS / "PirataOne-Regular.ttf"), s)
F_BODY = lambda s: ImageFont.truetype(str(FONTS / "IMFellEnglish-Regular.ttf"), s)
F_ITAL = lambda s: ImageFont.truetype(str(FONTS / "IMFellEnglish-Italic.ttf"), s)
F_MONO = lambda s: ImageFont.truetype(r"C:\Windows\Fonts\consola.ttf", s)
W, H = 1920, 1080
VX, VY, VW, VH = 0, 96, 1440, 900
SX = VW
PARCH = (246, 238, 219); GOLD = (221, 186, 117); DIM = (150, 138, 120); BLOOD = (170, 36, 36)
BG = (16, 12, 11)
LOCAL = datetime.timezone(datetime.timedelta(hours=-5))
plan = json.load(open(HERE / "plan.json", encoding="utf-8"))
only = set(sys.argv[1:])

T0 = datetime.datetime(2026, 11, 8, 12, tzinfo=LOCAL)
T1 = datetime.datetime(2026, 12, 8, 12, tzinfo=LOCAL)

def dt(s): return datetime.datetime.fromisoformat(s).astimezone(LOCAL)

def wrap(pen, text, font, width):
    words, lines, cur = text.split(), [], ""
    for w in words:
        nxt = (cur + " " + w).strip()
        if pen.textlength(nxt, font=font) <= width: cur = nxt
        else: lines.append(cur); cur = w
    if cur: lines.append(cur)
    return lines

def pretty_anim(a):
    return a.replace("_", " ") if a else "No body animation (consumable)"

def stats_line(v):
    d = v.get("effect") or {}
    kind = d.get("kind", "")
    bits = [kind.replace("_", " ")] if kind else []
    for k, lab in (("radius", "radius"), ("range", "range"), ("pierce", "pierce"), ("count", "count")):
        if d.get(k): bits.append(f"{lab} {d[k]:g}" if isinstance(d[k], (int, float)) else f"{lab} {d[k]}")
    if v.get("cooldown"): bits.append(f"{v['cooldown']:g}s cooldown")
    if v.get("stamina"): bits.append(f"{v['stamina']:g} stamina")
    return " \u00b7 ".join(bits)

def source_lines(v):
    w = dt(v["when"])
    if v["kind"] == "commit":
        return ("GIT COMMIT", f"{v['commit'][:7]}  \u00b7  {w:%b %d, %Y  %H:%M}", v["subject"])
    after = v.get("after_commit")
    return ("PACKAGED BUILD", f"{w:%b %d, %Y  %H:%M}",
            f"Exported build \u201c{v['build']}\u201d (dist/), made after commit {after[:7]}" if after else "Exported game build")

def panel(ability, vi, v, brightened, path):
    img = Image.new("RGBA", (W, H), BG + (255,))
    pen = ImageDraw.Draw(img)
    # transparent video window
    pen.rectangle([VX, VY, VX + VW - 1, VY + VH - 1], fill=(0, 0, 0, 0))
    # header
    pen.rectangle([0, 0, W, VY - 1], fill=(28, 20, 18, 255))
    pen.line([0, VY - 2, W, VY - 2], fill=BLOOD, width=3)
    name = (v.get("name") or ability["name"] or ability["id"]).upper()
    pen.text((28, 8), name.title() if name.isupper() else name, font=F_HEAD(68), fill=PARCH)
    n = len(ability["versions"])
    tag = f"VERSION {vi + 1} OF {n}"
    f = F_HEAD(44); tw = pen.textlength(tag, font=f)
    pen.text((W - tw - 30, 20), tag, font=f, fill=GOLD)
    item = (v.get("def_item") or "").replace("_", " ")
    if item:
        f2 = F_BODY(26)
        x = 40 + pen.textlength(name.title(), font=F_HEAD(68))
        pen.text((x, 44), item, font=f2, fill=DIM)
    # sidebar
    x0, y = SX + 30, VY + 26; width = W - x0 - 28
    kind, line1, line2 = source_lines(v)
    pen.text((x0, y), kind, font=F_HEAD(30), fill=GOLD); y += 40
    pen.text((x0, y), line1, font=F_MONO(21), fill=PARCH); y += 32
    for ln in wrap(pen, line2, F_ITAL(23), width)[:3]:
        pen.text((x0, y), ln, font=F_ITAL(23), fill=DIM); y += 28
    y += 22; pen.line([x0, y, W - 28, y], fill=(70, 52, 44), width=1); y += 20
    pen.text((x0, y), "DESCRIPTION", font=F_HEAD(30), fill=GOLD); y += 42
    for ln in wrap(pen, v["description"], F_BODY(31), width)[:8]:
        pen.text((x0, y), ln, font=F_BODY(31), fill=PARCH); y += 38
    y += 22; pen.line([x0, y, W - 28, y], fill=(70, 52, 44), width=1); y += 20
    pen.text((x0, y), "ANIMATION", font=F_HEAD(30), fill=GOLD); y += 42
    for ln in wrap(pen, pretty_anim(v["animation"]), F_BODY(29), width)[:2]:
        pen.text((x0, y), ln, font=F_BODY(29), fill=PARCH); y += 34
    st = stats_line(v)
    if st:
        y += 18
        pen.text((x0, y), "EFFECT", font=F_HEAD(30), fill=GOLD); y += 42
        for ln in wrap(pen, st, F_BODY(26), width)[:2]:
            pen.text((x0, y), ln, font=F_BODY(26), fill=PARCH); y += 32
    # changes vs previous version
    if vi > 0:
        p = ability["versions"][vi - 1]; ch = []
        if p["animation"] != v["animation"]: ch.append("new animation")
        if p["description"] != v["description"]: ch.append("new description")
        if not ch: ch.append("same animation & text; art/VFX/feel revised")
        y += 18
        pen.text((x0, y), "CHANGED SINCE V%d" % vi, font=F_HEAD(30), fill=GOLD); y += 42
        for ln in wrap(pen, ", ".join(ch).capitalize(), F_ITAL(26), width)[:3]:
            pen.text((x0, y), ln, font=F_ITAL(26), fill=PARCH); y += 32
    if v.get("same_look_since"):
        y += 18
        note = f"Looks the same in recordings as far back as {dt(v['same_look_since']):%b %d}."
        for ln in wrap(pen, note, F_ITAL(24), width)[:2]:
            pen.text((x0, y), ln, font=F_ITAL(24), fill=DIM); y += 30
    if brightened:
        note = "Footage brightened for legibility (night arena)"
        for i, ln in enumerate(wrap(pen, note, F_ITAL(21), width)):
            pen.text((x0, VY + VH - 60 + i * 24), ln, font=F_ITAL(21), fill=DIM)
    # timeline strip
    ty = VY + VH + 42
    lx0, lx1 = 140, W - 140
    pen.text((28, ty - 16), f"{T0:%b %d}", font=F_BODY(24), fill=DIM)
    pen.text((lx1 + 20, ty - 16), f"{T1:%b %d}", font=F_BODY(24), fill=DIM)
    pen.line([lx0, ty, lx1, ty], fill=(90, 70, 60), width=3)
    def xpos(w):
        f = (dt(w) - T0).total_seconds() / (T1 - T0).total_seconds()
        return lx0 + max(0, min(1, f)) * (lx1 - lx0)
    for j, o in enumerate(ability["versions"]):
        x = xpos(o["when"]); r = 13 if j == vi else 8
        col = BLOOD if j == vi else (120, 100, 86)
        pen.ellipse([x - r, ty - r, x + r, ty + r], fill=col, outline=PARCH if j == vi else None, width=2)
        lab = f"V{j + 1}"
        f = F_BODY(28 if j == vi else 23)
        pen.text((x - pen.textlength(lab, font=f) / 2, ty - 46 if j % 2 == 0 else ty + 14), lab, font=f,
                 fill=PARCH if j == vi else DIM)
    img.save(path)

def luma(media, frame):
    r = subprocess.run(["ffmpeg", "-v", "error", "-i", media, "-vf", f"select=eq(n\\,{frame}),scale=64:40,format=gray",
                        "-frames:v", "1", "-f", "rawvideo", "-"], capture_output=True)
    b = r.stdout
    return sum(b) / max(1, len(b))

def clip_range(v):
    s, e, p = v["start"], v["end"], v.get("press")
    if p is not None and p > s:
        s = max(s, p - 24)
    e = min(e, s + 270)
    return s, e

chapters = []; concat = []
t_acc = 0.0
# intro card
intro_png, intro = OUT / "intro.png", OUT / "intro.mp4"
img = Image.new("RGB", (W, H), BG); pen = ImageDraw.Draw(img)
n_ab = len(plan); n_cl = sum(len(a["versions"]) for a in plan)
def centered(y, text, font, fill):
    pen.text(((W - pen.textlength(text, font=font)) / 2, y), text, font=font, fill=fill)
centered(300, "Blood Champions", F_HEAD(120), PARCH)
centered(450, "Player abilities through git history", F_BODY(56), GOLD)
pen.line([660, 550, 1260, 550], fill=BLOOD, width=3)
centered(590, f"{n_ab} abilities  \u00b7  {n_cl} versions (max 3 each)  \u00b7  {T0:%b %d} \u2013 Dec 07, 2026", F_BODY(36), PARCH)
centered(650, "Each version is real gameplay recorded from that commit or exported build, with the description it shipped with.", F_ITAL(30), DIM)
centered(700, "Abilities appear alphabetically by internal id; names on screen are the names each version used.", F_ITAL(30), DIM)
img.save(intro_png)
subprocess.run(["ffmpeg", "-v", "error", "-y", "-loop", "1", "-framerate", "60", "-i", str(intro_png), "-f", "lavfi", "-i",
                "anullsrc=r=48000:cl=stereo", "-t", "4", "-vf", "fade=t=in:d=0.5,fade=t=out:st=3.5:d=0.5,format=yuv420p",
                "-c:v", "libx264", "-preset", "medium", "-crf", "19", "-pix_fmt", "yuv420p", "-r", "60",
                "-c:a", "aac", "-b:a", "160k", "-ar", "48000", "-ac", "2", str(intro)], check=True)
chapters.append((0.0, 4.0, "Intro")); concat.append(intro); t_acc = 4.0
for ability in plan:
    for vi, v in enumerate(ability["versions"]):
        tag = f"{ability['id']}-v{vi + 1}"
        s, e = clip_range(v)
        out = CLIPS / f"{tag}.mp4"
        if only and ability["id"] not in only and out.exists():
            dur = (e - s) / 60
            chapters.append((t_acc, t_acc + dur, f"{v.get('name') or ability['name']} \u2014 V{vi + 1}/{len(ability['versions'])}"))
            concat.append(out); t_acc += dur
            continue
        mid = (s + e) // 2
        L = luma(v["media"], mid)
        bright = L < 55
        png = PANELS / f"{tag}.png"
        panel(ability, vi, v, bright, png)
        out = CLIPS / f"{tag}.mp4"
        grade = ",eq=gamma=1.75:brightness=0.03:saturation=1.15" if bright else ""
        fc = (f"[0:v]trim=start_frame={s}:end_frame={e},setpts=PTS-STARTPTS,delogo=x=1:y=1:w=350:h=64,crop=1180:738:50:46,"
              f"scale={VW}:{VH}:flags=lanczos{grade},format=yuv420p[g];"
              f"[1:v][g]overlay={VX}:{VY}:shortest=1,format=yuv420p,fps=60[v];"
              f"[0:a]atrim=start={s/60:.4f}:end={e/60:.4f},asetpts=PTS-STARTPTS,aresample=48000,"
              f"aformat=channel_layouts=stereo,afade=t=in:d=0.08,afade=t=out:st={max(0,(e-s)/60-0.12):.3f}:d=0.12[a]")
        cmd = ["ffmpeg", "-v", "error", "-y", "-i", v["media"], "-loop", "1", "-framerate", "60", "-i", str(png),
               "-filter_complex", fc, "-map", "[v]", "-map", "[a]", "-t", f"{(e - s) / 60:.4f}",
               "-c:v", "libx264", "-preset", "medium", "-crf", "19", "-pix_fmt", "yuv420p", "-r", "60",
               "-c:a", "aac", "-b:a", "160k", "-ar", "48000", "-ac", "2", str(out)]
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode:
            print("FAIL", tag, r.stderr[-800:]); continue
        dur = (e - s) / 60
        chapters.append((t_acc, t_acc + dur, f"{v.get('name') or ability['name']} \u2014 V{vi + 1}/{len(ability['versions'])}"))
        concat.append(out); t_acc += dur
        print(f"ok {tag:22s} {s}-{e} luma={L:.0f}{' brightened' if bright else ''}", flush=True)

(OUT / "concat.txt").write_text("".join(f"file '{p.as_posix()}'\n" for p in concat), encoding="utf-8")
meta = [";FFMETADATA1", "title=Blood Champions - player ability history"]
for a, b, t in chapters:
    meta += ["[CHAPTER]", "TIMEBASE=1/1000", f"START={int(a*1000)}", f"END={int(b*1000)}", f"title={t}"]
(OUT / "chapters.ffmeta").write_text("\n".join(meta) + "\n", encoding="utf-8")
json.dump(chapters, open(OUT / "chapters.json", "w", encoding="utf-8"), indent=1)
print("clips", len(concat), "duration", round(t_acc, 1))
