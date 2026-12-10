import json, subprocess
from pathlib import Path
HERE = Path(r"C:\tmp\ironwood\blood_champions") / ".runtime/attack-history-review/ability-montage/work"; HERE.mkdir(parents=True, exist_ok=True)
CL = Path(r"C:\tmp\ironwood\blood_champions\.runtime\attack-history-review\ability-montage\clips")
plan = json.load(open(HERE / "plan.json", encoding="utf-8"))
W, H = 160, 100
def frames(p):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(p), "-vf", f"crop=1440:900:0:96,scale={W}:{H},format=gray",
                          "-f", "rawvideo", "-"], capture_output=True).stdout
    n = W * H
    return [raw[i:i + n] for i in range(0, len(raw) - n + 1, n)]
def diff(a, b):
    m = min(len(a), len(b))
    tot = 0
    for i in range(0, m, 2):
        x, y = a[i], b[i]
        tot += sum(abs(p - q) for p, q in zip(x[::4], y[::4])) / (len(x) / 4)
    return tot / max(1, len(range(0, m, 2)))
res = {}
for a in plan:
    vs = a["versions"]
    for i in range(1, len(vs)):
        p, v = vs[i - 1], vs[i]
        if p["animation"] == v["animation"] and p["description"] == v["description"]:
            d = diff(frames(CL / f"{a['id']}-v{i}.mp4"), frames(CL / f"{a['id']}-v{i+1}.mp4"))
            res[f"{a['id']} v{i}->v{i+1}"] = round(d, 2)
            print(f"{a['id']:16s} v{i}->v{i+1} same-sig diff={d:.2f}", flush=True)
json.dump(res, open(HERE / "dups.json", "w"), indent=1)
