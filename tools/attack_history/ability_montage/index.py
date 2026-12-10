import json, datetime
from pathlib import Path
ROOT = Path(r"C:\tmp\ironwood\blood_champions")
M = ROOT / ".runtime/attack-history-review/ability-montage"
plan = json.load(open(M / "work/plan.json", encoding="utf-8"))
ch = json.load(open(M / "chapters.json", encoding="utf-8"))
LOCAL = datetime.timezone(datetime.timedelta(hours=-5))
ts = lambda s: f"{int(s)//60}:{int(s)%60:02d}"
lines = ["# Player ability history — index", "",
         "Video: [player-ability-history.mp4](player-ability-history.mp4) (1920x1080 60fps, chapters embedded, original game audio).", "",
         "| Time | Ability | Ver | Source | Animation | Description |", "|---|---|---|---|---|---|"]
i = 1  # skip intro chapter
for a in plan:
    for vi, v in enumerate(a["versions"]):
        start = ch[i][0]; i += 1
        w = datetime.datetime.fromisoformat(v["when"]).astimezone(LOCAL)
        src = f"`{v['commit'][:7]}` {w:%b %d}" if v["kind"] == "commit" else f"build *{v['build']}* {w:%b %d}"
        desc = v["description"].replace("|", "/")
        lines.append(f"| {ts(start)} | {v.get('name') or a['name']} | {vi+1}/{len(a['versions'])} | {src} | {v['animation'] or '—'} | {desc} |")
(M / "INDEX.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
print(i, len(ch))
