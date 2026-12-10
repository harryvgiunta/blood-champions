"""Inventory every performed player-ability take under captures/final."""
import json, subprocess, collections, sys
from pathlib import Path

ROOT = Path(r"C:\tmp\ironwood\blood_champions")
FINAL = ROOT / ".runtime/attack-history-review/captures/final"
OUT = (Path(r"C:\tmp\ironwood\blood_champions") / ".runtime/attack-history-review/ability-montage/work") / "takes.json"

def commit_info(sha):
    r = subprocess.run(["git", "-C", str(ROOT), "show", "-s", "--format=%H|%cI|%s", sha],
                       capture_output=True, text=True, encoding="utf-8")
    if r.returncode:
        return None
    h, d, s = r.stdout.strip().split("|", 2)
    return {"commit": h, "date": d, "subject": s}

takes = []
cache = {}
for man in FINAL.rglob("manifest.json"):
    if man.parent.name in ("cases",) or man.parent.parent.name == "cases":
        continue
    try:
        m = json.loads(man.read_text(encoding="utf-8"))
    except Exception as e:
        print("bad", man, e); continue
    if not isinstance(m, dict) or "takes" not in m:
        continue
    src = man.with_name("source.json")
    s = json.loads(src.read_text(encoding="utf-8")) if src.exists() else {}
    snap = (s.get("native_snapshot") or {}).get("origin") or {}
    sha = snap.get("commit")
    media = m.get("media_path")
    media = (man.parent / "rehearsal.avi") if not media else Path(media)
    if not media.is_absolute():
        media = ROOT / media
    for t in m["takes"]:
        d = t.get("definition") or {}
        if sha and sha not in cache:
            cache[sha] = commit_info(sha)
        takes.append({
            "id": t.get("id"), "name": d.get("name"), "description": d.get("description"),
            "animation": t.get("animation") or d.get("animation"), "item": d.get("item") or t.get("main"), "def_item": d.get("item") or "", "stamina": d.get("stamina_cost"), "cooldown": d.get("cooldown"),
            "effect": d.get("effect"), "errors": t.get("errors"),
            "start": t.get("start_frame", t.get("start_draw")), "end": t.get("end_frame_exclusive", t.get("end_draw")),
            "press": t.get("press_draw"), "view": t.get("view"),
            "media": str(media), "media_exists": media.exists(), "manifest": str(man.relative_to(ROOT)),
            "group": man.relative_to(FINAL).parts[0], "profile": s.get("profile"),
            "pack": s.get("pack"), "commit": sha, "commit_info": cache.get(sha),
            "visual_hashes": s.get("visual_resource_hashes"), "script_hashes": s.get("script_hashes"),
            "draw_offset": m.get("draw_offset"),
        })

OUT.write_text(json.dumps(takes, indent=1), encoding="utf-8")
print("takes:", len(takes))
by = collections.defaultdict(list)
for t in takes: by[t["id"]].append(t)
print("abilities:", len(by))
for k in sorted(by):
    ts = by[k]
    commits = {t["commit"] for t in ts if t["commit"]}
    descs = {t["description"] for t in ts}
    anims = {t["animation"] for t in ts}
    errs = sum(1 for t in ts if t["errors"])
    print(f"{k:22s} takes={len(ts):3d} commits={len(commits):2d} packs={len({t['pack'] for t in ts if t['pack']}):2d} descs={len(descs)} anims={len(anims)} err={errs} nomedia={sum(not t['media_exists'] for t in ts)}")
groups = collections.Counter(t["group"] for t in takes)
print(groups)
